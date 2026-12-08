import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/admin_shell_screen.dart';
import 'package:flutter_admin_app/features/admin/attendance_corrections_sheet.dart';
import 'package:flutter_admin_app/features/admin/attendance_member_picker.dart';
import 'package:flutter_admin_app/features/admin/compensation_workspace.dart';
import 'package:flutter_admin_app/features/admin/gym_media_manager.dart';
import 'package:flutter_admin_app/features/admin/gym_operations_workspace.dart';
import 'package:flutter_admin_app/features/admin/gym_rewards_workspace.dart';
import 'package:flutter_admin_app/features/admin/member_form_sheet.dart';
import 'package:flutter_admin_app/features/admin/member_import_sheet.dart';
import 'package:flutter_admin_app/features/admin/platform_rewards_workspace.dart';
import 'package:flutter_admin_app/features/admin/self_enrollment_qr_renderer.dart';
import 'package:flutter_admin_app/features/auth/session_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show BrandedStartupLoader;
import 'package:provider/provider.dart';

class _FakeAdminRepository extends AdminRepository {
  _FakeAdminRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  Map<String, dynamic> lastPreviewImportCall = const {};
  String? confirmedPreviewToken;
  int? toggledLinkId;
  int? approvedCorrectionId;
  String? submittedPrivacyRequestType;

  @override
  Future<Map<String, dynamic>> fetchPrivacyConsents() async {
    return {
      'items': [
        {
          'purpose': 'core_account',
          'title': 'Core Account Operations',
          'description': 'Required to manage your gym workspace.',
          'required': true,
          'granted': true,
        },
        {
          'purpose': 'notifications',
          'title': 'Operational Notifications',
          'description': 'Receive renewal, due, and attendance alerts.',
          'required': false,
          'granted': true,
        },
      ],
    };
  }

  @override
  Future<List<Map<String, dynamic>>> fetchMyPrivacyRequests() async {
    return [
      if (submittedPrivacyRequestType != null)
        {
          'id': 1,
          'type': submittedPrivacyRequestType,
          'status': 'submitted',
          'created_at': '2026-12-04T10:00:00Z',
        },
    ];
  }

  @override
  Future<void> submitMyPrivacyRequest(String type, String? details) async {
    submittedPrivacyRequestType = type;
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    return const PaginatedResponse(
      items: [],
      currentPage: 1,
      lastPage: 1,
      total: 0,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchGymReport(
    String reportKey, {
    Map<String, dynamic>? queryParameters,
  }) async {
    return {
      'key': reportKey,
      'title': 'Gym Reports Overview',
      'description': 'Operational reporting dashboard across revenue and check-ins.',
      'summary_cards': [
        {'label': 'Monthly Collection', 'value': 'Rs 2,45,000', 'hint': 'Recorded'},
      ],
      'chart_cards': [
        {'label': 'Revenue', 'value': 'Rs 2,45,000', 'hint': 'Selected period'},
      ],
      'charts': {
        'revenue': [
          {'date': '2026-12-01', 'label': '01 Dec', 'value': 12000},
          {'date': '2026-12-02', 'label': '02 Dec', 'value': 18500},
          {'date': '2026-12-03', 'label': '03 Dec', 'value': 15000},
          {'date': '2026-12-04', 'label': '04 Dec', 'value': 22000},
        ],
        'attendance': [
          {'date': '2026-12-01', 'label': '01 Dec', 'value': 38},
          {'date': '2026-12-02', 'label': '02 Dec', 'value': 44},
          {'date': '2026-12-03', 'label': '03 Dec', 'value': 41},
          {'date': '2026-12-04', 'label': '04 Dec', 'value': 46},
        ],
      },
      'columns': ['Branch', 'Members', 'Collection'],
      'rows': [
        ['Downtown Branch', '92', 'Rs 1,60,000'],
      ],
      'filter_options': {
        'branches': [
          {'id': 20, 'name': 'Downtown Branch'},
        ],
        'trainers': const [],
        'plans': const [],
        'statuses': {'': 'All statuses', 'active': 'Active'},
      },
    };
  }

  @override
  Future<Map<String, dynamic>> fetchGymContext() async {
    return {
      'gyms': [
        {
          'id': 10,
          'name': 'Iron Temple',
          'branches': [
            {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
            {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
          ],
        },
      ],
      'branches': [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
        {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchDashboard(String role) async {
    return {
      'total_members': 142,
      'active_members': 118,
      'expired_members': 14,
      'expiring_soon': 10,
      'today_check_ins': 46,
      'members_in_gym_count': 9,
      'pending_corrections_count': 2,
      'pending_dues': 18500,
      'overdue_dues': 6000,
      'monthly_collection': 245000,
      'custom_fee_members_count': 5,
      'total_trainers': 6,
      'trainer_member_ratio': '1:20',
      'pending_trial_requests': 3,
      'onboarding': {'completed': true},
      'visibility': {
        'member_data': true,
        'billing': true,
        'attendance': true,
        'trainers': true,
        'trials': true,
      },
      'charts': {
        'collections': [
          {'date': '2026-12-01', 'value': 12000},
          {'date': '2026-12-02', 'value': 18500},
          {'date': '2026-12-03', 'value': 15000},
          {'date': '2026-12-04', 'value': 22000},
        ],
        'attendance': [
          {'date': '2026-12-01', 'value': 38},
          {'date': '2026-12-02', 'value': 44},
          {'date': '2026-12-03', 'value': 41},
          {'date': '2026-12-04', 'value': 46},
        ],
      },
      'branch_snapshots': [
        {
          'id': 20,
          'name': 'Downtown Branch',
          'is_active': true,
          'members_count': 92,
          'today_check_ins': 31,
          'pending_dues': 11000,
        },
        {
          'id': 21,
          'name': 'Westside Branch',
          'is_active': true,
          'members_count': 50,
          'today_check_ins': 15,
          'pending_dues': 7500,
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchCompensation({
    String? month,
    int? branchId,
  }) async {
    return {
      'month': month ?? '2026-12',
      'can_manage': true,
      'overview': {
        'active_profiles': 2,
        'salary_commitment': 45000,
        'earned_commission': 6500,
        'net_payable': 51500,
        'paid': 20000,
        'remaining': 31500,
      },
      'profiles': [
        {
          'id': 1,
          'user_id': 11,
          'worker_type': 'trainer',
          'monthly_salary': 25000,
          'payout_day': 5,
          'is_active': true,
          'user': {'id': 11, 'name': 'Aarav Coach'},
        },
      ],
      'statements': [
        {
          'id': 101,
          'user_id': 11,
          'month': month ?? '2026-12',
          'salary_amount': 25000,
          'commission_amount': 6500,
          'net_payable_amount': 31500,
          'paid_amount': 0,
          'remaining_amount': 31500,
          'status': 'draft',
          'user': {'id': 11, 'name': 'Aarav Coach'},
        },
      ],
      'earnings': [
        {
          'id': 201,
          'amount': 6500,
          'status': 'earned',
          'earned_on': '2026-12-02',
          'recipient': {'id': 11, 'name': 'Aarav Coach'},
          'allocation': {'category': 'pt'},
          'membership': {
            'member': {'name': 'Riya Sharma'},
            'membership_plan': {'name': 'Quarterly PT'},
          },
        },
      ],
      'team_members': [
        {'id': 11, 'name': 'Aarav Coach', 'worker_type': 'trainer'},
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchSelfEnrollment({int? branchId}) async {
    return {
      'links': [
        {
          'id': 7,
          'name': 'Main Desk Enrollment',
          'branch_name': 'Downtown Branch',
          'is_active': true,
          'public_url': 'https://gymatlas.in/join/demo-token',
          'submissions_count': 4,
        },
      ],
      'submissions': [
        {
          'id': 91,
          'submitted_name': 'Karan Verma',
          'submitted_email': 'karan@example.com',
          'submitted_phone': '+919999988888',
          'outcome': 'enrolled',
          'created_at': '2026-12-03T09:00:00Z',
        },
      ],
    };
  }

  @override
  Future<Uint8List> fetchSelfEnrollmentQrSvgBytes(
    int linkId, {
    bool download = false,
  }) async {
    const sampleSvg = '''
<?xml version="1.0"?>
<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400" viewBox="0 0 400 400">
  <rect x="0" y="0" width="400" height="400" fill="#ffffff"/>
  <path fill="#065f46" d="M40,40L120,40L120,120L40,120ZM280,40L360,40L360,120L280,120ZM40,280L120,280L120,360L40,360Z"/>
</svg>
''';
    return Uint8List.fromList(sampleSvg.codeUnits);
  }

  @override
  Future<Map<String, dynamic>> toggleSelfEnrollmentLink(int linkId) async {
    toggledLinkId = linkId;
    return {'id': linkId, 'is_active': false};
  }

  @override
  Future<Map<String, dynamic>> previewMemberCsvImport({
    required String csvText,
  }) async {
    lastPreviewImportCall = {'csv_text': csvText};
    return {
      'token': 'preview-tok-123',
      'summary': {
        'total': 1,
        'ready': 1,
        'duplicates': 0,
        'errors': 0,
        'warnings': 0,
      },
      'rows': [
        {
          'row_number': 2,
          'status': 'ready',
          'input': {
            'name': 'Meera Nair',
            'email': 'meera@example.com',
            'phone': '9876543210',
            'branch': 'Downtown Branch',
          },
          'normalized': {'name': 'Meera Nair', 'email': 'meera@example.com'},
          'errors': const [],
          'warnings': const [],
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> confirmMemberCsvImport({
    required String previewToken,
  }) async {
    confirmedPreviewToken = previewToken;
    return {'imported_count': 1, 'membership_count': 1, 'skipped_count': 0};
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchAttendanceCorrections({
    int page = 1,
    int perPage = 20,
    String? status,
    int? branchId,
  }) async {
    return PaginatedResponse(
      items: [
        {
          'id': 55,
          'status': 'pending',
          'requested_check_in_at': '2026-12-03T07:30:00+05:30',
          'reason': 'Scanner offline at morning rush',
          'member': {'id': 31, 'name': 'Vikram Singh'},
          'reviewed_by': 1,
          'reviewed_by_user': {'id': 1, 'name': 'Owner Admin'},
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 1,
    );
  }

  @override
  Future<Map<String, dynamic>> approveAttendanceCorrection(
    int correctionId, {
    String? notes,
  }) async {
    approvedCorrectionId = correctionId;
    return {'id': correctionId, 'status': 'approved'};
  }

  @override
  Future<Map<String, dynamic>> fetchRewardOverview(int gymId) async {
    return {
      'gym_enabled': true,
      'global_enabled': true,
      'timezone': 'Asia/Kolkata',
      'summary': {
        'active_members': 48,
        'gym_points': 1290,
        'owner_awards': 6,
        'referrals': 3,
      },
      'branches': const [],
      'leaderboard': [
        {'rank': 1, 'display_name': 'Neha Kapoor', 'points': 320},
      ],
      'conversions': [
        {
          'id': 1,
          'inviter_name': 'Neha Kapoor',
          'invitee_name': 'Rohan Das',
          'awarded_at': '2026-12-01T10:00:00+05:30',
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchRewardPerks(int gymId) async => {
    'perks': const [],
    'claims': const [],
  };

  @override
  Future<List<Map<String, dynamic>>> fetchRewardClosures(int gymId) async =>
      const [];

  @override
  Future<Map<String, dynamic>> fetchRewardGoals(int gymId) async => {
    'goals': const [],
    'global_goals': const [],
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardAwards(
    int gymId, {
    int page = 1,
  }) async =>
      const PaginatedResponse(items: [], currentPage: 1, lastPage: 1, total: 0);

  @override
  Future<List<Map<String, dynamic>>> searchRewardMembers(
    int gymId,
    String search,
  ) async {
    const members = [
      {
        'id': 11,
        'name': 'Neha Kapoor',
        'email': 'neha@example.com',
        'monthly_remaining_points': 80,
      },
      {
        'id': 12,
        'name': 'Rohan Das',
        'email': 'rohan@example.com',
        'monthly_remaining_points': 100,
      },
    ];
    final q = search.trim().toLowerCase();
    if (q.isEmpty) return members;
    return members
        .where((m) => m['name'].toString().toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardLedger(
    int gymId, {
    int page = 1,
    String? sourceType,
    String? search,
  }) async => PaginatedResponse(
    items: const [
      {
        'id': 801,
        'type': 'attendance_checkin',
        'gym_points': 12,
        'earned_at': '2026-12-03T08:00:00+05:30',
        'member': {'name': 'Neha Kapoor'},
      },
    ],
    currentPage: 1,
    lastPage: 1,
    total: 1,
  );
}

class _ScopeTestRepository extends _FakeAdminRepository {
  final requests = <({int? branchId, Completer<Map<String, dynamic>> response})>[];

  @override
  Future<Map<String, dynamic>> fetchDashboard(String role) {
    final response = Completer<Map<String, dynamic>>();
    requests.add((branchId: activeBranchId, response: response));
    return response.future;
  }
}

class _PaymentTestRepository extends _FakeAdminRepository {
  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async => PaginatedResponse(
    items: path == '/gym/members'
        ? [
            {'id': 19, 'name': 'Settled Member'},
            {'id': 20, 'name': 'Member With Dues'},
          ]
        : [],
    currentPage: 1,
    lastPage: 1,
    total: 2,
  );

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymDues({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async => const PaginatedResponse(
    items: [
      {
        'id': 209,
        'member_id': 20,
        'member': {'id': 20, 'name': 'Member With Dues'},
        'due_amount': 900,
      },
    ],
    currentPage: 1,
    lastPage: 1,
    total: 1,
  );

  @override
  Future<Map<String, dynamic>> fetchGymPaymentReports({
    Map<String, dynamic>? queryParameters,
  }) async => {};
}

class _StaffScopeRepository extends _FakeAdminRepository {
  @override
  Future<Map<String, dynamic>> fetchGymContext() async => {
    ...await super.fetchGymContext(),
    'direct_permissions': [],
    'scope_permissions': {
      '10': {
        'gym': [],
        'branches': {
          '20': [],
          '21': ['manage_attendance', 'view_billing'],
        },
      },
    },
  };
}

class _OnboardingPendingRepository extends _FakeAdminRepository {
  @override
  Future<Map<String, dynamic>> fetchDashboard(String role) async {
    final base = await super.fetchDashboard(role);
    return {
      ...base,
      'onboarding': {
        'completed': false,
        'completed_count': 2,
        'total_steps': 4,
        'progress_percent': 50,
        'steps': [
          {'key': 'gym_profile', 'label': 'Complete gym profile', 'completed': true},
          {'key': 'branches', 'label': 'Add first branch', 'completed': true},
          {'key': 'plans', 'label': 'Create membership plan', 'completed': false},
          {'key': 'members', 'label': 'Add first member', 'completed': false},
        ],
      },
    };
  }
}

class _AnnouncementsWorkspaceRepository extends _FakeAdminRepository {
  Map<String, dynamic>? lastPublishedAnnouncement;
  final List<Map<String, dynamic>> _items = <Map<String, dynamic>>[
    {
      'id': 401,
      'title': 'Sunday recovery stretch session',
      'message': 'Join Coach Vikram at 8:00 AM in Studio B.',
      'audience_type': 'gym_wide',
      'recipient_count': 118,
      'created_at': '2026-12-05T10:30:00Z',
    },
  ];

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/branches') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Downtown Branch'},
          {'id': 21, 'name': 'Westside Branch'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/members') {
      return const PaginatedResponse(
        items: [
          {'id': 501, 'name': 'Priya Nair'},
          {'id': 502, 'name': 'Aman Agarwal'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/announcements') {
      return PaginatedResponse(
        items: List<Map<String, dynamic>>.from(_items),
        currentPage: 1,
        lastPage: 1,
        total: _items.length,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      search: search,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<void> publishAnnouncement(
    String role,
    Map<String, dynamic> payload,
  ) async {
    lastPublishedAnnouncement = payload;
    _items.insert(0, {
      'id': 402,
      'title': payload['title'],
      'message': payload['message'],
      'audience_type': payload['audience_type'] ?? 'gym_wide',
      'branch_id': payload['branch_id'],
      'recipient_count': 118,
      'created_at': '2026-12-06T11:00:00Z',
    });
  }
}

class _AttendanceTestRepository extends _FakeAdminRepository {
  _AttendanceTestRepository({this.showCheckIn = false});

  final bool showCheckIn;
  static const _checkIn = {
    'id': 77,
    'member': {
      'id': 31,
      'name': 'Vikram Singh',
      'avatar': 'https://example.test/vikram.jpg',
    },
    'branch': {'id': 20, 'name': 'Downtown Branch'},
    'check_in_method': 'manual',
    'checked_in_at': '2026-12-06T09:30:00+05:30',
    'notes': 'Checked in at front desk',
  };

  final todayQueries = <Map<String, dynamic>>[];
  Map<String, dynamic> historyQuery = {};
  Map<String, dynamic>? manualPayload;
  DioException? manualError;

  @override
  Future<void> manualAttendance(Map<String, dynamic> payload) async {
    manualPayload = payload;
    final error = manualError;
    if (error != null) throw error;
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async => switch (path) {
    '/gym/branches' => const PaginatedResponse(
      items: [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      ],
      currentPage: 1,
      lastPage: 1,
      total: 1,
    ),
    '/gym/members' => PaginatedResponse(
      items: [
        for (var i = 0; i < 240; i++)
          {'id': 1000 + i, 'name': 'Gym Member $i', 'branch_id': 20},
        {
          'id': 31,
          'name': 'Vikram Singh',
          'branch_id': 20,
          'phone': '+91 98765 43210',
          'email': 'vikram@example.test',
          'avatar': 'https://example.test/vikram.jpg',
          'member_profile': {'membership_status': 'active'},
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 241,
    ),
    _ => super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      search: search,
      queryParameters: queryParameters,
    ),
  };

  @override
  Future<Map<String, dynamic>> fetchGymAttendanceTodayOverview({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async {
    todayQueries.add({...?queryParameters});
    return {
      'page': PaginatedResponse<Map<String, dynamic>>(
        items: [if (showCheckIn) _checkIn],
        currentPage: 1,
        lastPage: 1,
        total: queryParameters?['check_in_method'] == null ? 12 : 0,
      ),
      'current_presence': <Map<String, dynamic>>[],
      'pending_corrections_count': 1,
    };
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymAttendance({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async {
    historyQuery = {...?queryParameters};
    return PaginatedResponse(
      items: [if (showCheckIn) _checkIn],
      currentPage: 1,
      lastPage: 1,
      total: showCheckIn ? 1 : 0,
    );
  }
}

AppUser _ownerUser() => AppUser.fromJson({
  'id': 1,
  'name': 'Gym Owner',
  'email': 'owner@gymatlas.in',
  'is_active': true,
  'active_role': 'gym_owner',
  'roles': ['gym_owner'],
  'permissions': ['gym.view', 'member.manage', 'payment.manage'],
  'gyms': [
    {
      'id': 10,
      'name': 'Iron Temple',
      'branches': [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      ],
    },
  ],
  'branches': [
    {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
  ],
});

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets(
    'Attendance keeps summary totals when filtering and opens corrections in a sheet',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _AttendanceTestRepository();
      final session = SessionController()..user = _ownerUser();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Attendance',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Iron Temple · All branches'), findsNothing);
      expect(find.text('1 branch · 6 members'), findsNothing);
      expect(find.byTooltip('Admin actions'), findsNothing);
      expect(find.byTooltip('Refresh workspace'), findsNothing);
      expect(find.text('Today’s check-ins'), findsOneWidget);
      expect(find.text('No check-ins yet'), findsOneWidget);
      expect(find.text('Biometric Desk'), findsNothing);
      await tester.tap(find.byTooltip('Attendance filters'));
      await tester.pumpAndSettle();
      expect(find.text('Start date'), findsNothing);
      await tester.tap(find.text('All members'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'vikram@example');
      await tester.pumpAndSettle();
      expect(find.text('1 member'), findsOneWidget);
      await tester.tap(find.text('Vikram Singh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All methods'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manual').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(
        repo.todayQueries,
        contains(containsPair('check_in_method', 'manual')),
      );
      expect(repo.todayQueries, contains(containsPair('member_id', 31)));
      expect(find.text('No matching check-ins'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);

      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance history'), findsOneWidget);
      expect(repo.historyQuery['check_in_method'], 'manual');
      await tester.tap(find.byTooltip('Attendance filters applied'));
      await tester.pumpAndSettle();
      expect(find.text('Start date'), findsOneWidget);
      expect(find.text('End date'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(repo.historyQuery.containsKey('check_in_method'), isFalse);
      expect(repo.historyQuery.containsKey('member_id'), isFalse);

      await tester.tap(find.text('Corrections').last);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('New Correction Request'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select member'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '#31');
      await tester.pumpAndSettle();
      expect(find.text('Active'), findsOneWidget);
      final selectedMemberName = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.text('Vikram Singh'),
      );
      await tester.tap(selectedMemberName);
      await tester.pumpAndSettle();
      expect(selectedMemberName, findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close corrections'));
      await tester.pumpAndSettle();
      expect(find.text('Attendance history'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Today and History cards use the member photo and fall back to initials', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: session,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: AdminShellScreen(
            repository: _AttendanceTestRepository(showCheckIn: true),
            initialDestinationTitle: 'Attendance',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    void expectMemberPhoto() {
      final photo = find.byWidgetPredicate(
        (widget) => widget is Image &&
            widget.image is ResizeImage &&
            (widget.image as ResizeImage).imageProvider ==
                const NetworkImage('https://example.test/vikram.jpg'),
      );
      expect(find.text('Vikram Singh'), findsOneWidget);
      expect(photo, findsOneWidget);
      // Unmocked image requests fail in widget tests, exercising the initials fallback.
      expect(find.text('VS'), findsOneWidget);
    }

    expectMemberPhoto();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expectMemberPhoto();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Attendance check-in details and actions stay reachable with large text',
    (tester) async {
      _setPhoneViewport(tester);
      tester.view.physicalSize = const Size(800, 375);
      final session = SessionController()..user = _ownerUser();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(1.6),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: AdminShellScreen(
              repository: _AttendanceTestRepository(showCheckIn: true),
              initialDestinationTitle: 'Attendance',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final verticalScroll = find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      );
      await tester.scrollUntilVisible(
        find.text('Open visit').hitTestable(),
        80,
        scrollable: verticalScroll,
      );
      expect(find.text('Checked by System'), findsOneWidget);
      await tester.tap(find.text('Open visit').hitTestable());
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Check-in details'), findsNothing);
      await tester.drag(verticalScroll, const Offset(0, 600));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Manual check-in').hitTestable(),
        80,
        scrollable: verticalScroll,
      );
      await tester.tap(find.text('Manual check-in'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byTooltip('Close manual check-in'), findsOneWidget);
      await tester.tap(find.byTooltip('Close manual check-in'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Corrections').last.hitTestable(),
        80,
        scrollable: verticalScroll,
      );
      await tester.tap(find.text('Corrections').last);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close corrections').hitTestable(), findsOneWidget);
      expect(find.text('New Correction Request').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Manual attendance finds and checks in a member from a large roster', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    tester.view.physicalSize = const Size(375, 812);
    final repository = _AttendanceTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: session,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: AdminShellScreen(
            repository: repository,
            initialDestinationTitle: 'Attendance',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Manual check-in'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final search = find.descendant(of: sheet, matching: find.byType(TextField));
    expect(find.text('241 members'), findsOneWidget);
    await tester.enterText(search, '9876543210');
    await tester.pumpAndSettle();
    expect(find.text('1 member'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.byType(Image)),
      findsOneWidget,
    );
    await tester.tap(find.text('Vikram Singh'));
    await tester.pumpAndSettle();
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    final request = RequestOptions(path: '/gym/attendance/manual');
    repository.manualError = DioException.badResponse(
      statusCode: 422,
      requestOptions: request,
      response: Response<Map<String, dynamic>>(
        requestOptions: request,
        statusCode: 422,
        data: {
          'message': 'Validation failed.',
          'errors': {
            'member_id': ['This member has already checked in today.'],
          },
        },
      ),
    );
    await tester.tap(find.text('Record check-in'));
    await tester.pumpAndSettle();
    expect(
      find.text('This member has already checked in today.'),
      findsOneWidget,
    );
    expect(find.byType(BottomSheet), findsOneWidget);

    repository.manualError = null;
    await tester.ensureVisible(find.text('Record check-in'));
    await tester.tap(find.text('Record check-in'));
    await tester.pumpAndSettle();

    expect(repository.manualPayload, containsPair('member_id', 31));
    expect(repository.manualPayload, containsPair('branch_id', 20));
    expect(repository.manualPayload, isNot(contains('checked_in_at')));
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Manual check-in recorded.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('payment picker does not offer another member’s dues', (tester) async {
    _setPhoneViewport(tester);
    final repo = _PaymentTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: session,
      child: MaterialApp(
        theme: AppTheme.build(),
        home: AdminShellScreen(
          initialDestinationTitle: 'Payments',
          repository: repo,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Collect Payment').first);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    await tester.tap(
      find.descendant(of: sheet, matching: find.byType(DropdownButton<int>)).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settled Member').last);
    await tester.pumpAndSettle();

    expect(find.text('This member has no unpaid memberships in this list.'), findsOneWidget);
    final membershipPicker = tester.widgetList<DropdownButton<int>>(
      find.descendant(of: sheet, matching: find.byType(DropdownButton<int>)),
    ).last;
    expect(membershipPicker.items, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching branches discards an older dashboard response', (tester) async {
    _setPhoneViewport(tester);
    final repo = _ScopeTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: session,
      child: MaterialApp(home: AdminShellScreen(repository: repo)),
    ));
    await tester.pump();
    expect(repo.requests.single.branchId, isNull);

    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Active gym & branch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('WORKSPACE PREVIEW'), findsNothing);
    expect(find.text('Active gym'), findsOneWidget);
    await tester.ensureVisible(find.text('Westside Branch'));
    await tester.pump();
    await tester.tap(find.text('Westside Branch'));
    await tester.pump();
    await tester.tap(find.text('Save scope'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repo.requests.last.branchId, 21);
    repo.requests.last.response.complete({'active_members': 21});
    await tester.pumpAndSettle();
    repo.requests.first.response.completeError(StateError('Outdated dashboard request'));
    await tester.pumpAndSettle();

    expect(find.text('Westside Branch'), findsOneWidget);
    expect(find.text('Gym overview'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('front desk sees permitted workspaces in the grouped menu', (tester) async {
    _setPhoneViewport(tester);
    final repo = _StaffScopeRepository();
    final session = SessionController()..user = AppUser.fromJson({
      'id': 19,
      'active_role': 'gym_staff',
      'roles': ['gym_staff'],
      'permissions': ['gym.view', 'gym.dashboard.view', 'member.view', 'attendance.view'],
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: session,
      child: MaterialApp(home: AdminShellScreen(repository: repo)),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('admin-bottom-nav')), findsNothing);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('admin-side-nav')), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Gym operations'), findsNothing);
    expect(find.text('Staff'), findsNothing);
    expect(find.text('Reports'), findsNothing);
    expect(find.text('Rewards'), findsNothing);

    await tester.tap(find.text('Active gym & branch'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Westside Branch').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Westside Branch').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save scope'));
    await tester.pumpAndSettle();

    // After switching to Westside Branch, Attendance becomes permitted in the side nav.
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    final sideNavAttendance = find.descendant(
      of: find.byKey(const ValueKey('admin-side-nav')),
      matching: find.text('Attendance'),
    );
    await tester.scrollUntilVisible(
      sideNavAttendance,
      160,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('admin-side-nav-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
    expect(sideNavAttendance, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('AppUser merges active staff_assignments custom_permissions', () {
    final staff = AppUser.fromJson({
      'id': 5,
      'name': 'Front Desk',
      'email': 'desk@gymatlas.in',
      'is_active': true,
      'active_role': 'gym_staff',
      'roles': ['gym_staff'],
      'permissions': ['gym.view', 'member.view'],
      'gyms': const [],
      'branches': const [],
      'staff_assignments': [
        {
          'gym_id': 10,
          'status': 'active',
          'custom_permissions': ['manage_attendance', 'view_billing'],
        },
        {
          'gym_id': 11,
          'status': 'inactive',
          'custom_permissions': ['manage_staff'],
        },
      ],
    });

    expect(staff.hasPermission('manage_attendance'), isTrue);
    expect(staff.hasPermission('view_billing'), isTrue);
    expect(staff.hasPermission('manage_staff'), isFalse);
  });

  testWidgets(
    'CompensationWorkspace renders salary_amount, net_payable_amount, and nested commission audit on 360px screen',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CompensationWorkspace(appUser: _ownerUser(), repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.textContaining('Aarav Coach'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Aarav Coach'), findsWidgets);
      expect(find.textContaining('31,500'), findsWidgets);

      await tester.scrollUntilVisible(
        find.textContaining('Commission Audit'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.textContaining('Commission Audit'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Riya Sharma'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.textContaining('Riya Sharma'), findsOneWidget);
      expect(find.textContaining('Quarterly PT'), findsOneWidget);
    },
  );

  testWidgets('Branches search, filter, and open detail and edit sheets', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _BranchWorkspaceTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: session,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: AdminShellScreen(
            repository: repo,
            initialDestinationTitle: 'Branches',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Locations'), findsOneWidget);
    expect(find.text('Total branches'), findsOneWidget);
    expect(find.text('2 branches'), findsOneWidget);
    expect(find.text('Check-ins today'), findsWidgets);

    await tester.enterText(find.byType(TextField).first, 'Downtown');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(repo.lastBranchQuery, containsPair('search', 'Downtown'));
    expect(find.text('Total branches'), findsOneWidget);
    expect(find.text('1 branch'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear branch search'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Inactive tab'));
    await tester.pumpAndSettle();
    expect(repo.lastBranchQuery, containsPair('status', 'inactive'));
    expect(find.text('North Branch'), findsOneWidget);

    await tester.tap(find.text('View branch').hitTestable());
    await tester.pumpAndSettle();
    final detailSheet = find.byType(BottomSheet);
    Finder inDetail(Finder item) => find.descendant(of: detailSheet, matching: item);
    expect(inDetail(find.text('North Branch')), findsOneWidget);
    expect(inDetail(find.text('Location and hours')), findsOneWidget);
    expect(inDetail(find.text('07:00 – 21:00')), findsOneWidget);

    await tester.tap(inDetail(find.text('Facilities')));
    await tester.pumpAndSettle();
    expect(inDetail(find.text('Recovery room')), findsOneWidget);
    expect(inDetail(find.text('Location and hours')), findsNothing);

    await tester.tap(inDetail(find.text('Photos')));
    await tester.pumpAndSettle();
    expect(inDetail(find.text('No branch photos yet')), findsOneWidget);
    expect(inDetail(find.text('Add photos')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(inDetail(find.byTooltip('Actions for North Branch')));
    await tester.pumpAndSettle();
    expect(find.text('Activate branch'), findsOneWidget);
    expect(find.text('Delete branch'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(800, 360);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    await tester.pumpAndSettle();
    expect(inDetail(find.text('Photos')), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    await tester.pumpAndSettle();

    await tester.tap(inDetail(find.byTooltip('Edit branch')));
    await tester.pumpAndSettle();
    expect(find.text('Branch details'), findsOneWidget);
    final nameField = find.widgetWithText(TextFormField, 'Branch name');
    await tester.enterText(nameField, 'North Training Center');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes').hitTestable());
    await tester.pumpAndSettle();
    expect(repo.branchUpdate, containsPair('name', 'North Training Center'));
    expect(repo.branchUpdate, containsPair('is_active', false));
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(800, 360);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Locations'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Payroll sheets preserve details and submit a valid partial payout', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _PayrollWorkspaceTestRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: CompensationWorkspace(appUser: _ownerUser(), repository: repo),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final monthBefore = repo.requestedMonth;
    await tester.tap(find.byTooltip('Payroll filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(repo.requestedMonth, monthBefore);
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(repo.requestedMonth, isNot(monthBefore));

    final search = find.byType(TextField).first;
    await tester.enterText(search, 'No employee matches');
    await tester.pumpAndSettle();
    expect(find.text('No matching records'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear payroll search'));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    final statement = find.widgetWithText(TextButton, 'View statement');
    await tester.scrollUntilVisible(
      statement,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(statement);
    await tester.pumpAndSettle();
    await tester.tap(statement);
    await tester.pumpAndSettle();
    expect(find.text('No payouts recorded yet.'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final payoutAction = find.widgetWithText(TextButton, 'Record payout');
    await tester.ensureVisible(payoutAction);
    await tester.pumpAndSettle();
    await tester.tap(payoutAction);
    await tester.pumpAndSettle();
    final amount = find.widgetWithText(TextFormField, 'Payout amount (Rs) *');
    await tester.enterText(amount, '32000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Record payout'),
    ).last);
    await tester.pumpAndSettle();
    expect(find.text('Exceeds remaining balance'), findsOneWidget);
    expect(repo.payout, isNull);

    await tester.enterText(amount, '5000');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('Record payout'),
    ).last);
    await tester.pumpAndSettle();
    expect(repo.payout, containsPair('amount', 5000.0));
    expect(find.text('Payout recorded.'), findsOneWidget);

    final profiles = find.text('Salary Profiles');
    await tester.scrollUntilVisible(
      profiles,
      -180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(profiles.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add salary profile').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Team member *'), findsOneWidget);
    expect(find.text('Save salary profile').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(800, 360);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Add salary profile'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'SelfEnrollmentWorkspace uses 2-tab layout without filters/search, puts link actions in three-dots menu, and renders submissions',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Self-Enrollment QR',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Compact summary strip (no redundant Self-enrollment heading), primary CTAs, and 2-tab AtlasPillTabBar.
      expect(find.text('Self-enrollment'), findsNothing);
      expect(find.text('QR links'), findsWidgets);
      expect(find.text('Submissions'), findsWidgets);
      expect(find.text('All'), findsNothing);
      expect(find.byTooltip('Enrollment filters'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Share desk poster'), findsOneWidget);
      expect(find.text('Copy primary link'), findsOneWidget);
      expect(find.text('Main Desk Enrollment'), findsOneWidget);

      // Actions are inside the three-dots menu instead of inline card footer buttons.
      expect(find.text('Disable'), findsNothing);
      expect(find.byTooltip('Link actions'), findsOneWidget);
      await tester.tap(find.byTooltip('Link actions'));
      await tester.pumpAndSettle();
      expect(find.text('Display QR'), findsOneWidget);
      expect(find.text('Display Poster'), findsOneWidget);
      expect(find.text('Copy Link'), findsOneWidget);
      expect(find.text('Share QR'), findsOneWidget);
      expect(find.text('Share Poster'), findsOneWidget);
      expect(find.text('Disable'), findsOneWidget);
      expect(find.text('Rotate Link'), findsOneWidget);

      // Open Display QR sheet and switch to Desk Poster preview.
      await tester.tap(find.text('Display QR'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('QR Code'), findsOneWidget);
      expect(find.text('Desk Poster'), findsOneWidget);
      expect(find.text('Point camera to enroll'), findsOneWidget);

      await tester.tap(find.text('Desk Poster'));
      await tester.pumpAndSettle();
      expect(find.text('GYMATLAS · WALK-IN ENROLLMENT'), findsOneWidget);
      expect(
        find.text('1. Scan QR  ·  2. Fill profile  ·  3. Start training'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Close display qr'));
      await tester.pumpAndSettle();

      // Open Display Poster directly from three-dots menu.
      await tester.tap(find.byTooltip('Link actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Display Poster'));
      await tester.pumpAndSettle();
      expect(find.text('GYMATLAS · WALK-IN ENROLLMENT'), findsOneWidget);
      await tester.tap(find.byTooltip('Close display qr'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Link actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Disable'));
      await tester.pumpAndSettle();
      expect(find.text('Disable enrollment link?'), findsOneWidget);
      await tester.tap(find.text('Disable Link'));
      await tester.pumpAndSettle();
      expect(repo.toggledLinkId, 7);

      // Switch to Submissions tab to inspect walk-in sign-ups.
      await tester.tap(find.text('Submissions').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Main Desk Enrollment'), findsNothing);
      expect(find.text('Karan Verma'), findsOneWidget);
      expect(find.textContaining('karan@example.com'), findsOneWidget);
      expect(find.text('enrolled'), findsOneWidget);
    },
  );

  testWidgets(
    'renderSelfEnrollmentQrPng rasterizes backend SVG into PNG bytes for QR and poster',
    (tester) async {
      const sampleSvg = '''
<?xml version="1.0"?>
<svg xmlns="http://www.w3.org/2000/svg" width="400" height="400" viewBox="0 0 400 400">
  <rect x="0" y="0" width="400" height="400" fill="#ffffff"/>
  <path fill="#065f46" d="M40,40L120,40L120,120L40,120ZM280,40L360,40L360,120L280,120ZM40,280L120,280L120,360L40,360Z"/>
</svg>
''';
      final svgBytes = Uint8List.fromList(sampleSvg.codeUnits);

      final qrPng = await tester.runAsync(
        () => renderSelfEnrollmentQrPng(
          svgBytes: svgBytes,
          poster: false,
          title: 'Iron Temple',
          subtitle: 'Downtown Branch',
        ),
      );
      final posterPng = await tester.runAsync(
        () => renderSelfEnrollmentQrPng(
          svgBytes: svgBytes,
          poster: true,
          title: 'Iron Temple',
          subtitle: 'Downtown Branch',
        ),
      );

      expect(qrPng, isNotNull);
      expect(qrPng!.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
      expect(posterPng, isNotNull);
      expect(posterPng!.sublist(0, 4), equals([0x89, 0x50, 0x4E, 0x47]));
    },
  );

  testWidgets(
    'Member CSV Import sheet enables Preview on typing and renders input row details',
    (tester) async {
      final repo = _FakeAdminRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showMemberCsvImportSheet(
                  context: context,
                  repository: repo,
                ),
                child: const Text('Open Import'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Import'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextField).first,
        'name,email\nMeera Nair,meera@example.com',
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Preview Import'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview Import'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('#2 · Meera Nair'));
      await tester.pumpAndSettle();
      expect(find.text('#2 · Meera Nair'), findsOneWidget);
      expect(find.textContaining('Downtown Branch'), findsOneWidget);

      await tester.ensureVisible(find.textContaining('Confirm & Import'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Confirm & Import'));
      await tester.pumpAndSettle();
      expect(repo.confirmedPreviewToken, 'preview-tok-123');
    },
  );

  testWidgets(
    'AttendanceCorrectionsView renders on 360px without casting integer reviewed_by',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AttendanceCorrectionsView(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.textContaining('Vikram Singh'), findsOneWidget);
      expect(find.textContaining('Scanner offline'), findsOneWidget);
    },
  );

  testWidgets('Events uses the roster filters, bookings sheet and event form', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _OperationsRosterTestRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: GymOperationsWorkspace(
            title: 'Events',
            appUser: _ownerUser(),
            repository: repo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Total events'), findsOneWidget);
    expect(find.text('Morning Mobility'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Upcoming tab'));
    await tester.pumpAndSettle();
    expect(find.text('Upcoming events'), findsOneWidget);

    await tester.tap(find.text('View bookings').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Event bookings'), findsOneWidget);
    expect(find.text('Meera Booking'), findsOneWidget);
    await tester.tap(find.byTooltip('Attendance for Meera Booking'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark attended'));
    await tester.pumpAndSettle();
    expect(repo.attendance, (44, 501, 'attended'));

    await tester.tap(find.bySemanticsLabel('Drafts tab'));
    await tester.pumpAndSettle();
    expect(find.text('Morning Mobility'), findsNothing);
    await tester.tap(find.text('Load more events').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Coach Workshop'), findsOneWidget);
    expect(repo.pages, contains(2));

    await tester.tap(find.text('Create event').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Event details'), findsOneWidget);
    expect(find.text('Event name *'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Biometric Devices separates scans and maps an explicitly chosen member', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _OperationsRosterTestRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: GymOperationsWorkspace(
            title: 'Biometric Devices',
            appUser: _ownerUser(),
            repository: repo,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Device roster'), findsOneWidget);
    expect(find.text('Front Desk Terminal'), findsOneWidget);
    await tester.tap(find.text('Setup'));
    await tester.pumpAndSettle();
    expect(find.text('Device setup'), findsOneWidget);
    expect(find.text('https://gym.test/api/biometric/devices/demo/events'), findsOneWidget);
    await tester.tap(find.text('Done').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit device'));
    await tester.pumpAndSettle();
    expect(find.text('Device details'), findsOneWidget);
    expect(find.text('Scan types'), findsWidgets);
    await tester.tap(find.byTooltip('Close edit biometric device'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Actions for Front Desk Terminal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manage member enrollment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meera Booking').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Prepare enrollment').hitTestable().last);
    await tester.pumpAndSettle();
    expect(repo.enrollment, (91, 201, 'fingerprint'));
    expect(find.text('Waiting for capture'), findsOneWidget);
    await tester.tap(find.text('Confirm capture').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm enrollment').hitTestable());
    await tester.pumpAndSettle();
    expect(repo.confirmedEnrollment, 401);
    expect(find.text('Enrolled'), findsOneWidget);
    await tester.tap(find.byTooltip('Close member biometrics'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Connect device').hitTestable());
    await tester.pumpAndSettle();
    final setupForm = find.byType(BottomSheet);
    await tester.enterText(find.widgetWithText(TextField, 'Device name *'), 'Secondary terminal');
    await tester.tap(find.descendant(of: setupForm, matching: find.text('Connect device')).hitTestable());
    await tester.pumpAndSettle();
    expect(repo.createdDevice?['name'], 'Secondary terminal');
    expect(find.text('Device token (X-GymAtlas-Device-Token)'), findsOneWidget);
    expect(find.text('one-time-test-token'), findsOneWidget);
    await tester.tap(find.text('Done').hitTestable());
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Unmatched tab'));
    await tester.pumpAndSettle();
    expect(find.text('From the latest 30 scans'), findsOneWidget);
    expect(find.text('Matched Member'), findsNothing);
    await tester.tap(find.text('Map to member').hitTestable());
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final mapAction = find.descendant(of: sheet, matching: find.text('Map to member'));
    await tester.tap(mapAction);
    await tester.pumpAndSettle();
    expect(repo.mapped, isNull);
    await tester.tap(find.text('Meera Booking').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(mapAction);
    await tester.pumpAndSettle();
    expect(repo.mapped, (302, 91));
    expect(find.text('No unmatched scans'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Rewards keeps standings and management workflows accessible through one section menu',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _RewardsRosterTestRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: GymRewardsWorkspace(appUser: _ownerUser(), repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1,290'), findsOneWidget);
      expect(find.text('Neha Kapoor'), findsOneWidget);
      expect(find.text('Last 30 days'), findsOneWidget);
      await tester.tap(find.byTooltip('Rewards settings'));
      await tester.pumpAndSettle();
      expect(find.text('Enable rewards for this gym'), findsOneWidget);
      await tester.tap(find.byTooltip('Close rewards settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Award points').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Find an active member'), findsOneWidget);
      // Pre-loaded active members and quick point presets render cleanly.
      expect(find.text('Neha Kapoor'), findsWidgets);
      expect(find.text('+20 pts'), findsOneWidget);
      await tester.tap(find.byTooltip('Close award points'));
      await tester.pumpAndSettle();

      Future<void> openSection(String label) async {
        await tester.tap(find.byTooltip('Switch rewards section'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).hitTestable());
        await tester.pumpAndSettle();
      }

      await openSection('Referrals');
      expect(find.textContaining('Rohan Das'), findsOneWidget);
      expect(find.text('1,290'), findsNothing);

      await openSection('Points ledger');
      expect(find.textContaining('Neha Kapoor'), findsOneWidget);

      await openSection('Award history');
      expect(find.text('Achievement awards'), findsOneWidget);

      await openSection('Perks');
      expect(find.text('Add perk'), findsOneWidget);
      expect(find.text('Member claims'), findsOneWidget);

      await openSection('Closures');
      await tester.tap(find.text('Edit closed days').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Monday'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Rewards surfaces pending perk claims banner, claim filters, and ledger type filters',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _RichRewardsTestRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: GymRewardsWorkspace(appUser: _ownerUser(), repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('1 perk claim waiting for fulfillment'),
        findsOneWidget,
      );

      await tester.tap(find.text('Review'));
      await tester.pumpAndSettle();
      expect(find.text('Gym-funded perks'), findsOneWidget);
      expect(find.text('Aarav Shah'), findsOneWidget);
      expect(find.text('Priya Nair'), findsNothing);

      await tester.tap(find.widgetWithText(FilterChip, 'Fulfilled'));
      await tester.pumpAndSettle();
      expect(find.text('Priya Nair'), findsOneWidget);
      expect(find.text('Aarav Shah'), findsNothing);

      final ledgerChip = find.widgetWithText(ChoiceChip, 'Points ledger');
      await tester.ensureVisible(ledgerChip);
      await tester.pumpAndSettle();
      await tester.tap(ledgerChip);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Visits'));
      await tester.pumpAndSettle();
      expect(repo.lastLedgerSourceType, 'attendance');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Rewards lets gym owner view and create custom gym goals', (
    tester,
  ) async {
    _setPhoneViewport(tester);

    final repo = _GoalsAdminTestRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: GymRewardsWorkspace(appUser: _ownerUser(), repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Goals'));
    await tester.pumpAndSettle();

    expect(find.text('Gym goals'), findsOneWidget);
    expect(find.text('3 Visits This Week'), findsOneWidget);
    expect(find.text('Platform goals'), findsOneWidget);
    expect(find.text('Platform 25k Steps'), findsOneWidget);

    await tester.tap(find.text('Add goal'));
    await tester.pumpAndSettle();

    expect(find.text('Add gym goal'), findsOneWidget);
    expect(find.text('Gym points (1–200) *'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Goal title *'),
      'Monthly 12 Visits',
    );
    await tester.tap(find.text('Create goal'));
    await tester.pumpAndSettle();

    expect(repo.createdGymGoal?['title'], 'Monthly 12 Visits');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Rewards lets platform admin manage global goals and gym rewards participation',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _GoalsAdminTestRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(body: PlatformRewardsWorkspace(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Enabled gyms'), findsOneWidget);
      expect(find.text('Global reward goals'), findsOneWidget);
      expect(find.text('Platform 25k Steps'), findsOneWidget);

      await tester.tap(find.text('Add goal'));
      await tester.pumpAndSettle();

      expect(find.text('Add global goal'), findsOneWidget);
      expect(find.text('Global points (1–200) *'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Goal title *'),
        'Monthly 100k Steps',
      );
      await tester.tap(find.text('Create goal'));
      await tester.pumpAndSettle();

      expect(repo.createdPlatformGoal?['title'], 'Monthly 100k Steps');

      await tester.tap(find.widgetWithText(ChoiceChip, 'Gyms'));
      await tester.pumpAndSettle();

      expect(find.text('Atlas Club'), findsOneWidget);
      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();

      expect(repo.toggledPlatformGym, (gymId: 10, enabled: false));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('GymMediaManager renders upload controls on 360px width', (
    tester,
  ) async {
    _setPhoneViewport(tester);

    final repo = _FakeAdminRepository();
    Map<String, dynamic>? updatedProfile;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GymMediaManager(
              repository: repo,
              profile: const {'name': 'Iron Temple', 'city': 'Mumbai'},
              canEdit: true,
              onUpdated: (p) => updatedProfile = p,
              picker: _FakePhotoPicker(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Photos'), findsOneWidget);
    expect(find.text('Add photos'), findsOneWidget);
    expect(updatedProfile, isNull);
  });

  testWidgets(
    'AdminShellScreen renders 30-day trend charts, branch snapshots, and navigates on 360px width',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(home: AdminShellScreen(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-bottom-nav')), findsNothing);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('admin-side-nav')), findsOneWidget);
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('admin-unified-hero')), findsOneWidget);
      expect(find.text('ACTIVE GYM'), findsOneWidget);
      expect(find.text('Gym overview'), findsOneWidget);
      expect(find.text('Your next best move'), findsOneWidget);

      // Quick desk actions are exposed via the expandable FAB instead of taking inline space.
      expect(
        find.byKey(const ValueKey('admin-quick-actions-fab')),
        findsOneWidget,
      );
      expect(find.text('QUICK DESK ACTIONS'), findsNothing);

      final quickActionsButton = find.byKey(
        const ValueKey('admin-quick-actions-fab'),
      );
      await tester.tap(quickActionsButton);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('QUICK DESK ACTIONS'), findsOneWidget);
      expect(find.text('Add Member'), findsOneWidget);
      expect(find.text('Enroll new profile'), findsOneWidget);
      expect(find.text('Record Payment'), findsOneWidget);
      expect(find.text('Mark Attendance'), findsOneWidget);

      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.physicalSize = const Size(800, 360);
      addTearDown(tester.view.resetPadding);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(quickActionsButton).bottom,
        lessThanOrEqualTo(360 - 34),
      );
      final quickActionsList = find.ancestor(
        of: find.text('Add Member'),
        matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(quickActionsList, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('Create Plan').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('QUICK DESK ACTIONS'), findsNothing);

      tester.view.resetPadding();
      tester.view.physicalSize = const Size(360, 800);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('admin-operational-snapshot')),
        240,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Operational snapshot'), findsOneWidget);
      expect(find.text('Active Members'), findsOneWidget);
      expect(find.text('Today Check-ins'), findsOneWidget);
      expect(find.text('Monthly Collection'), findsOneWidget);
      expect(find.text('Pending Dues'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Live desk & floor queues'),
        240,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('4 need action'), findsOneWidget);
      expect(find.text('Membership Renewals'), findsOneWidget);
      expect(find.text('Overdue & Custom Pricing'), findsOneWidget);
      expect(find.text('Floor & Punch Corrections'), findsOneWidget);
      expect(find.text('Trial Leads & Coaching'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('admin-30d-trend-card')),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Attendance Trend'), findsOneWidget);
      expect(find.text('169 check-ins'), findsOneWidget);
      expect(find.text('Collections Trend'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('admin-30d-trend-card')),
          matching: find.text('Collections'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Collections Trend'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Branch Snapshots'),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Branch Snapshots'), findsOneWidget);
      expect(find.text('Westside Branch'), findsOneWidget);
    },
  );

  testWidgets(
    'BrandedStartupLoader renders Gym Atlas Admin branding on 360px width',
    (tester) async {
      _setPhoneViewport(tester);

      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(home: BrandedStartupLoader(audience: 'Admin')),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Atlas'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          'Gym Atlas Admin is getting ready. Start your Atlas journey.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AdminShellScreen opens Privacy & Consent and Account Deletion dialogs and renders Reports trend charts on 360px width',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            home: AdminShellScreen(
              initialDestinationTitle: 'Reports',
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Gym Reports'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('admin-reports-trend-card')),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Attendance Trend'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('admin-reports-trend-card')),
          matching: find.text('Collections'),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Revenue Trend'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Period Highlights'),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Period Highlights'), findsOneWidget);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      final sideNavScroll = find
          .descendant(
            of: find.byKey(const ValueKey('admin-side-nav-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Account & privacy'),
        220,
        scrollable: sideNavScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account & privacy'));
      await tester.pumpAndSettle();

      expect(find.text('Alert preferences'), findsOneWidget);
      expect(find.text('Privacy & consent'), findsOneWidget);
      await tester.tap(find.text('Data & account deletion'));
      await tester.pumpAndSettle();
      expect(find.text('Your privacy requests'), findsOneWidget);
      expect(find.text('New request'), findsOneWidget);
      await tester.tap(find.byTooltip('Close privacy requests'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Privacy & consent'));
      await tester.pumpAndSettle();
      expect(find.text('Optional features'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AdminShellScreen shows slim dismissible setup pill on Overview and omits checklist from Side Nav',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _OnboardingPendingRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(home: AdminShellScreen(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Slim 1-line pill is shown on Overview and opens the full checklist sheet on tap.
      expect(
        find.text('Setup 2/4 · Continue: Create membership plan'),
        findsOneWidget,
      );
      expect(find.text('Gym Setup Onboarding'), findsNothing);

      await tester.tap(
        find.text('Setup 2/4 · Continue: Create membership plan'),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Checklist progress'), findsOneWidget);
      expect(find.text('2/4 done'), findsOneWidget);
      expect(find.text('Create membership plan'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      // Dismissing the pill hides it on Overview.
      await tester.tap(find.byTooltip('Dismiss setup reminder'));
      await tester.pumpAndSettle();
      expect(
        find.text('Setup 2/4 · Continue: Create membership plan'),
        findsNothing,
      );

      // Side Navigation Drawer omits Gym Setup Checklist and top header omits Refresh/Admin actions.
      expect(find.byTooltip('Refresh workspace'), findsNothing);
      expect(find.byTooltip('Admin actions'), findsNothing);
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Gym Setup Checklist'), findsNothing);
    },
  );

  testWidgets(
    'AdminShellScreen replaces Notifications with Announcements in header and Side Nav without filter clutter',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _AnnouncementsWorkspaceRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(home: AdminShellScreen(repository: repo)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.byTooltip('Notifications'), findsNothing);
      expect(find.byTooltip('Announcements'), findsOneWidget);

      // Tap campaign icon on Overview header to open Announcements.
      await tester.tap(find.byTooltip('Announcements'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Announcements'), findsOneWidget);
      expect(find.text('Search announcements'), findsNothing);
      expect(find.text('All accessible branches'), findsNothing);
      expect(find.text('History (1)'), findsOneWidget);
      expect(find.text('Sunday recovery stretch session'), findsOneWidget);
      expect(find.text('118 members'), findsOneWidget);
      await tester.tap(find.text('New announcement'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Title'),
        'Holiday hours this Sunday',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Message'),
        'Club opens from 7 AM to 2 PM this Sunday.',
      );
      await tester.tap(find.text('Send announcement'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(repo.lastPublishedAnnouncement?['title'], 'Holiday hours this Sunday');
      expect(repo.lastPublishedAnnouncement?['branch_id'], isNull);
      expect(find.text('History (2)'), findsOneWidget);
      await tester.tap(find.text('Holiday hours this Sunday'));
      await tester.pumpAndSettle();
      expect(find.text('Club opens from 7 AM to 2 PM this Sunday.'), findsWidgets);
      await tester.tap(find.byTooltip('Close holiday hours this sunday'));
      await tester.pumpAndSettle();

      // Side Nav Drawer has no filter input, lists Announcements (no Notifications), and navigates back to Overview.
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.text('Filter workspaces...'), findsNothing);
      expect(find.text('Notifications'), findsNothing);

      final sideNavScroll = find
          .descendant(
            of: find.byKey(const ValueKey('admin-side-nav-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      final sideNavAnnouncements = find.descendant(
        of: find.byKey(const ValueKey('admin-side-nav')),
        matching: find.text('Announcements'),
      );
      await tester.scrollUntilVisible(
        sideNavAnnouncements,
        180,
        scrollable: sideNavScroll,
      );
      await tester.pumpAndSettle();
      expect(sideNavAnnouncements, findsOneWidget);

      await tester.scrollUntilVisible(
        find.descendant(
          of: find.byKey(const ValueKey('admin-side-nav')),
          matching: find.text('Overview'),
        ),
        -180,
        scrollable: sideNavScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('admin-side-nav')),
          matching: find.text('Overview'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Gym overview'), findsOneWidget);
    },
  );

  for (final remove in [false, true]) {
    testWidgets(
      'Member ${remove ? 'removal' : 'deactivation'} confirmation shows a failed request and can retry',
      (tester) async {
        _setPhoneViewport(tester);
        final pending = Completer<void>();
        final repo = _MemberManageTestRepository()
          ..memberAction = pending.future;
        final session = SessionController()..user = _ownerUser();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: session,
            child: MaterialApp(
              theme: AppTheme.build(),
              home: AdminShellScreen(
                repository: repo,
                initialDestinationTitle: 'Members',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('View profile').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.text('Manage').hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(
          find
              .text(remove ? 'Remove from Gym' : 'Deactivate Member')
              .hitTestable(),
        );
        await tester.pumpAndSettle();

        final calls = remove ? repo.removed : repo.deactivated;
        final dialog = find.byType(AlertDialog);
        final confirm = find.descendant(
          of: dialog,
          matching: find.widgetWithText(
            FilledButton,
            remove ? 'Remove member' : 'Deactivate',
          ),
        );
        expect(calls, isEmpty);
        await tester.tap(confirm);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(calls, [71]);
        expect(find.bySemanticsLabel('Completing action'), findsOneWidget);
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(dialog, findsOneWidget);

        pending.completeError(StateError('Test request failed'));
        await tester.pumpAndSettle();
        expect(
          find
              .descendant(
                of: dialog,
                matching: find.text('Something went wrong. Please try again.'),
              )
              .hitTestable(),
          findsOneWidget,
        );
        repo.memberAction = null;
        await tester.tap(confirm);
        await tester.pumpAndSettle();

        expect(calls, [71, 71]);
        expect(dialog, findsNothing);
        expect(find.text('Member profile'), findsNothing);
        expect(
          find.text(
            remove
                ? 'Member removed from this gym. History was retained.'
                : 'Member deactivated.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Member Manage opens shared confirmations and assigns a scoped plan',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _MemberManageTestRepository();
      final session = SessionController()..user = _ownerUser();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Members',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('View profile').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Manage').hitTestable());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Deactivate Member').hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Gym access for Member Priya'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.person_off_outlined), findsOneWidget);
      await tester.tap(find.text('Cancel').hitTestable());
      await tester.pumpAndSettle();
      expect(repo.deactivated, isEmpty);

      await tester.tap(find.text('Remove from Gym').hitTestable());
      await tester.pumpAndSettle();
      expect(find.textContaining('history will be kept'), findsOneWidget);
      expect(find.byIcon(Icons.person_remove_outlined), findsOneWidget);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(find.text('Remove member').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel').hitTestable());
      await tester.pumpAndSettle();
      expect(repo.removed, isEmpty);

      final previousMemberRequests = repo.memberCollectionRequests;
      await tester.tap(find.text('Assign Membership').hitTestable());
      await tester.pumpAndSettle();
      final assignSheet = find.byType(BottomSheet).last;
      Finder within(Finder child) =>
          find.descendant(of: assignSheet, matching: child);
      expect(within(find.text('Member Priya')), findsOneWidget);
      expect(within(find.text('Downtown Branch')), findsOneWidget);
      expect(within(find.text('Pricing adjustments')), findsNothing);
      expect(repo.memberCollectionRequests, previousMemberRequests);

      final choosePlan = within(
        find.widgetWithText(OutlinedButton, 'Choose membership plan'),
      );
      expect(choosePlan, findsOneWidget);
      await tester.ensureVisible(choosePlan);
      await tester.pumpAndSettle();
      await tester.tap(choosePlan);
      await tester.pumpAndSettle();
      expect(find.text('Westside Exclusive'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search plans'),
        'strength',
      );
      await tester.pumpAndSettle();
      expect(find.text('Flex Gym-wide'), findsNothing);
      await tester.tap(find.text('Strength Monthly').hitTestable());
      await tester.pumpAndSettle();
      expect(within(find.text('Ends on')), findsOneWidget);
      expect(within(find.text('Balance due')), findsOneWidget);
      final cash = within(
        find.widgetWithText(TextFormField, 'Amount paid now'),
      );
      await tester.ensureVisible(cash);
      await tester.enterText(cash, '1000');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final adjustments = within(find.text('Pricing adjustments'));
      await tester.ensureVisible(adjustments);
      await tester.tap(adjustments.hitTestable());
      await tester.pumpAndSettle();
      expect(within(find.text('Waive joining fee')), findsOneWidget);
      await tester.tap(
        within(find.text('Assign membership')).last.hitTestable(),
      );
      await tester.pumpAndSettle();

      expect(repo.assignedMemberId, 71);
      expect(repo.assignment, containsPair('membership_plan_id', 4));
      expect(repo.assignment, containsPair('branch_id', 20));
      expect(repo.assignment, containsPair('amount_paid', 1000.0));
      expect(repo.assignment!.containsKey('custom_joining_fee'), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Member roster searches, filters and keeps member actions reachable', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _MemberWorkspaceTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: session,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: AdminShellScreen(
            repository: repo,
            initialDestinationTitle: 'Members',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Member roster'), findsOneWidget);
    expect(find.text('1 member'), findsOneWidget);
    expect(find.text('Member Priya'), findsOneWidget);
    expect(find.text('MP'), findsOneWidget);
    expect(find.text('Membership ends'), findsOneWidget);

    await tester.tap(find.byTooltip('Member CSV actions'));
    await tester.pumpAndSettle();
    expect(find.text('Import CSV'), findsOneWidget);
    expect(find.text('Export CSV'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, 'priya@example.test');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(repo.query, containsPair('search', 'priya@example.test'));

    await tester.tap(find.byTooltip('Member filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All members'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expiring Soon'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All trainers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Coach Sameer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(repo.query, containsPair('status', 'expiring_soon'));
    expect(repo.query, containsPair('trainer_id', 8));

    final actions = find.byTooltip('Actions for Member Priya');
    await tester.ensureVisible(actions);
    await tester.tap(actions);
    await tester.pumpAndSettle();
    expect(find.text('Assign trainer'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Trainer roster filters and assigns a member from a large branch list',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _TrainerWorkspaceTestRepository();
      await _pumpTrainerWorkspace(tester, repo);
      expect(find.text('Team'), findsNothing);
      expect(find.text('Trainer roster'), findsOneWidget);
      expect(find.text('Total trainers'), findsOneWidget);
      expect(find.text('Coach Asha'), findsOneWidget);

      await tester.tap(find.byTooltip('Trainer filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All specializations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mobility').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(find.text('Coach Nikhil'), findsOneWidget);
      expect(find.text('Coach Asha'), findsNothing);
      await tester.tap(find.byTooltip('Trainer filters applied'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Coach Asha'));
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Activity')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Member check-ins this month'), findsOneWidget);
      expect(find.text('Updated coaching assignment'), findsOneWidget);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Members')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Current Client'), findsOneWidget);
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Assign members')),
      );
      await tester.pumpAndSettle();

      final search = find.descendant(
        of: sheet,
        matching: find.byType(TextField),
      );
      expect(repo.assignmentQuery?['branch_id'], 20);
      expect(find.text('242 members'), findsOneWidget);
      await tester.enterText(search, 'Current Client');
      await tester.pumpAndSettle();
      expect(find.text('Assigned'), findsOneWidget);
      await tester.enterText(search, '9876543222');
      await tester.pumpAndSettle();
      expect(find.text('Transfer Candidate'), findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Active')),
        findsOneWidget,
      );
      await tester.tap(find.text('Transfer Candidate'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign 1 member'));
      await tester.pumpAndSettle();
      expect(find.text('Reassign members?'), findsOneWidget);
      await tester.tap(find.text('Reassign'));
      await tester.pumpAndSettle();

      expect(repo.assignment?.$1, 61);
      expect(repo.assignment?.$2, [242]);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Members assigned to Coach Asha.'), findsOneWidget);

      await tester.tap(find.text('Coach Asha'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byTooltip('Trainer actions'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Release trainer'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('retain independent trainer access'),
        findsOneWidget,
      );
      await tester.tap(find.text('Release'));
      await tester.pumpAndSettle();
      expect(repo.releasedTrainerId, 61);
      expect(find.text('Coach Asha'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Trainer invitation and edit use the Staff sheet layout', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _TrainerWorkspaceTestRepository();
    await _pumpTrainerWorkspace(tester, repo);
    await tester.tap(find.text('Add trainer'));
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final sheetScroll = find
        .descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    expect(find.byTooltip('Close add trainer'), findsOneWidget);
    expect(find.text('New account'), findsOneWidget);
    expect(find.text('Existing user'), findsOneWidget);

    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();
    expect(repo.createdTrainer, isNull);
    expect(find.text('Trainer name is required'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Full name'),
      ),
      'Coach Riya',
    );
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Email address'),
      ),
      'riya@example.test',
    );
    await tester.scrollUntilVisible(
      find.descendant(of: sheet, matching: find.text('Strength')),
      180,
      scrollable: sheetScroll,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: sheet, matching: find.text('Strength')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();
    expect(repo.createdTrainer, containsPair('email', 'riya@example.test'));
    expect(repo.createdTrainer, containsPair('specialization', 'Strength'));
    expect(find.byType(BottomSheet), findsNothing);

    await tester.tap(find.text('Add trainer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Existing user'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(
          TextField,
          'Find existing Gym Atlas user',
        ),
      ),
      'existing@example.test',
    );
    await tester.tap(find.byTooltip('Search eligible users'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('Existing Coach')),
      findsOneWidget,
    );
    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();
    expect(repo.createdTrainer, containsPair('existing_user_id', 63));
    expect(repo.createdTrainer!.containsKey('email'), isFalse);

    await tester.tap(find.text('Coach Asha'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: sheet, matching: find.text('Edit')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close edit trainer'), findsOneWidget);
    expect(find.text('Coach Asha'), findsWidgets);
    final editScroll = find
        .descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;
    final primary = find.descendant(
      of: sheet,
      matching: find.widgetWithText(TextFormField, 'Primary specialization'),
    );
    await tester.scrollUntilVisible(primary, 180, scrollable: editScroll);
    await tester.pumpAndSettle();
    await tester.enterText(primary, 'Athletic Performance');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(
      repo.updatedTrainer,
      containsPair('specializations', ['Athletic Performance', 'Conditioning']),
    );
    expect(repo.updatedTrainerId, 61);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Trainer view permission only exposes the roster and profile', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    tester.view.physicalSize = const Size(800, 390);
    final repo = _TrainerWorkspaceTestRepository();
    final user = AppUser.fromJson({
      ..._ownerUser().toJson(),
      'active_role': 'gym_staff',
      'roles': ['gym_staff'],
      'permissions': ['trainer.view'],
    });
    await _pumpTrainerWorkspace(tester, repo, user: user, textScale: 1.5);
    expect(find.text('Add trainer'), findsNothing);
    expect(find.byTooltip('Trainer actions'), findsNothing);
    final coach = find.text('Coach Asha').hitTestable();
    await tester.scrollUntilVisible(
      coach,
      130,
      scrollable: find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(coach);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close trainer profile'), findsOneWidget);
    expect(find.text('Assign members'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Staff workspace follows Attendance design language and adds a staff member from bottom sheet',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _StaffWorkspaceTestRepository();
      final session = SessionController(
        apiClient: ApiClient(token: 'test-token', onUnauthorized: () async {}),
      )..user = _ownerUser();

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Staff',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Compact Attendance-style header and summary counts.
      expect(find.byTooltip('Admin actions'), findsNothing);
      expect(find.byTooltip('Refresh workspace'), findsNothing);
      expect(find.text('Team'), findsNothing);
      expect(find.text('Total staff'), findsOneWidget);
      expect(find.text('Managers'), findsOneWidget);
      expect(find.text('Staff roster'), findsOneWidget);
      expect(find.text('Priya Desk'), findsOneWidget);

      final mainScroll = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Rohan Manager'),
        180,
        scrollable: mainScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Rohan Manager'), findsOneWidget);
      await tester.drag(mainScroll, const Offset(0, 400));
      await tester.pumpAndSettle();

      // Searching narrows the roster while keeping Team summary totals intact.
      final rosterSearch = find.widgetWithText(
        TextField,
        'Search name, email, or phone',
      );
      await tester.enterText(rosterSearch, 'nobody@example.com');
      await tester.pumpAndSettle();
      expect(find.text('No matching staff members'), findsOneWidget);
      expect(find.text('2'), findsWidgets);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Priya Desk'), findsOneWidget);

      // Open Staff filters bottom sheet, filter to Branch Manager, then clear.
      await tester.tap(find.byTooltip('Staff filters'));
      await tester.pumpAndSettle();
      expect(find.text('Operating role'), findsOneWidget);
      await tester.tap(find.text('All roles'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Branch Manager').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(find.text('Rohan Manager'), findsOneWidget);
      expect(find.text('Priya Desk'), findsNothing);

      await tester.tap(find.byTooltip('Staff filters applied'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Priya Desk'), findsOneWidget);

      // Open Add staff member bottom sheet (AttendanceSheetFrame) and create a staff member.
      await tester.tap(find.text('Add staff member'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.byTooltip('Close add staff member'), findsOneWidget);
      expect(find.text('New account'), findsOneWidget);
      expect(find.text('Existing user'), findsOneWidget);

      final sheet = find.byType(BottomSheet);
      final sheetScroll = find
          .descendant(
            of: sheet,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;

      await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Full name'),
        ),
        'Ananya Rao',
      );
      await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Email address'),
        ),
        'ananya@gymatlas.in',
      );

      await tester.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('Downtown Branch')),
        180,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Downtown Branch')),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.descendant(
          of: sheet,
          matching: find.text('Manage Attendance & Devices'),
        ),
        180,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: sheet,
          matching: find.text('Manage Attendance & Devices'),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the pinned footer CTA inside the bottom sheet.
      await tester.tap(
        find.descendant(of: sheet, matching: find.text('Add staff member')).last,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(BottomSheet), findsNothing);
      expect(repo.createdStaffPayload?['name'], 'Ananya Rao');
      expect(repo.createdStaffPayload?['email'], 'ananya@gymatlas.in');
      expect(repo.createdStaffPayload?['role'], 'gym_staff');
      expect(repo.createdStaffPayload?['branch_ids'], contains(20));
      expect(
        repo.createdStaffPayload?['custom_permissions'],
        contains('manage_attendance'),
      );
      expect(find.text('Ananya Rao'), findsOneWidget);
    },
  );

  testWidgets(
    'Trial Requests workspace renders pipeline strip, pill tabs, filters, and workflows',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _TrialRequestsTestRepository();
      final session = SessionController()..user = _ownerUser();
      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Trial Requests',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Compact summary counts, pill tabs, search & Pending request card.
      expect(find.text('Pipeline'), findsNothing);
      expect(find.text('Converted'), findsOneWidget);
      expect(find.text('Pending requests'), findsOneWidget);
      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Scheduled'), findsWidgets);
      expect(find.text('All'), findsOneWidget);
      expect(find.text('Kavya Trial'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Decline'), findsOneWidget);

      // Search filters the active pipeline without altering top summary totals.
      final searchField = find.widgetWithText(
        TextField,
        'Search lead name, email, or phone',
      );
      await tester.enterText(searchField, 'missing-lead');
      await tester.pumpAndSettle();
      expect(find.text('No matching trial requests'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Kavya Trial'), findsOneWidget);

      // Accept Pending trial via confirmation dialog.
      await tester.tap(find.text('Accept'));
      await tester.pumpAndSettle();
      expect(find.text('Accept trial request?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Accept'));
      await tester.pumpAndSettle();
      expect(repo.acceptedTrialId, 101);
      expect(find.text('No matching trial requests'), findsNothing);

      // Switch to Scheduled tab -> Kavya Trial is now accepted; open Convert sheet.
      await tester.tap(find.text('Scheduled').last);
      await tester.pumpAndSettle();
      expect(find.text('Scheduled & completed'), findsOneWidget);
      expect(find.text('Kavya Trial'), findsOneWidget);

      await tester.tap(find.byTooltip('Trial actions').first);
      await tester.pumpAndSettle();
      expect(find.text('Assign trainer'), findsOneWidget);
      await tester.tap(find.text('Assign trainer'));
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.text('Coach Asha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Assignment'));
      await tester.pumpAndSettle();
      expect(repo.assignedTrainerCall, (101, 61));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      final mainScroll = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.drag(mainScroll, const Offset(0, -180));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert').first);
      await tester.pumpAndSettle();
      expect(find.text('Convert to member'), findsOneWidget);
      await tester.tap(find.text('Convert to Member'));
      await tester.pumpAndSettle();
      expect(repo.convertedTrialId, 101);

      // Verify Trial filters sheet opens cleanly.
      await tester.tap(find.byTooltip('Trial filters'));
      await tester.pumpAndSettle();
      expect(find.text('Stage / status'), findsOneWidget);
      expect(find.text('Trainer assignment'), findsOneWidget);
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Member add and edit use the Trainer and Staff sheet layout', (
    tester,
  ) async {
    _setPhoneViewport(tester);

    final repo = _MemberSheetTestRepository();
    final owner = AppUser.fromJson({
      'id': 1,
      'name': 'Gym Owner',
      'email': 'owner@gymatlas.in',
      'is_active': true,
      'active_role': 'gym_owner',
      'roles': ['gym_owner'],
      'permissions': [
        'gym.view',
        'member.view',
        'member.manage',
        'manage_members',
      ],
      'gyms': [
        {'id': 10, 'name': 'Iron Temple'},
      ],
      'branches': [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      ],
    });
    final session = SessionController()..user = owner;

    // Open Add Member via Quick Desk Actions on the shell to verify wiring.
    await tester.pumpWidget(
      ChangeNotifierProvider<SessionController>.value(
        value: session,
        child: MaterialApp(
          theme: AppTheme.build(),
          home: AdminShellScreen(repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('admin-quick-actions-fab')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add Member'));
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    expect(find.byTooltip('Close add member'), findsOneWidget);
    expect(find.text('New account'), findsOneWidget);
    expect(find.text('Existing user'), findsOneWidget);

    // Required name & email validation fires before API submission.
    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();
    expect(repo.createdMember, isNull);
    expect(find.text('Member name is required'), findsOneWidget);

    final sheetScroll = find
        .descendant(
          of: sheet,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        )
        .first;

    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Full name'),
      ),
      'Rohan Kapoor',
    );
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Email address'),
      ),
      'rohan@example.test',
    );

    Future<void> scrollToAndTap(Finder target) async {
      await tester.scrollUntilVisible(target, 140, scrollable: sheetScroll);
      await tester.pumpAndSettle();
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await scrollToAndTap(
      find.descendant(of: sheet, matching: find.text('Coach Asha')),
    );
    await scrollToAndTap(
      find.descendant(of: sheet, matching: find.text('Intermediate')),
    );
    await scrollToAndTap(
      find.descendant(of: sheet, matching: find.text('Male')),
    );
    await scrollToAndTap(
      find.descendant(of: sheet, matching: find.text('Fat loss')),
    );

    final heightField = find.descendant(
      of: sheet,
      matching: find.widgetWithText(TextFormField, 'Height (cm)'),
    );
    await tester.scrollUntilVisible(heightField, 140, scrollable: sheetScroll);
    await tester.pumpAndSettle();
    await tester.enterText(heightField, '178');
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Weight (kg)'),
      ),
      '74',
    );

    await tester.tap(find.text('Send invitation'));
    await tester.pumpAndSettle();

    expect(repo.createdMember, isNotNull);
    expect(repo.createdMember, containsPair('name', 'Rohan Kapoor'));
    expect(repo.createdMember, containsPair('email', 'rohan@example.test'));
    expect(repo.createdMember, containsPair('branch_id', 20));
    expect(repo.createdMember, containsPair('assigned_trainer_user_id', 61));
    expect(repo.createdMember, containsPair('experience_level', 'intermediate'));
    expect(repo.createdMember, containsPair('gender', 'male'));
    expect(repo.createdMember, containsPair('fitness_goal', 'Fat loss'));
    expect(repo.createdMember, containsPair('height_cm', 178.0));
    expect(repo.createdMember, containsPair('weight_kg', 74.0));
    expect(repo.createdMember, containsPair('status', 'active'));
    expect(find.byType(BottomSheet), findsNothing);

    // Existing user linking flow & Edit member flow via showMemberFormSheet.
    repo.createdMember = null;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => showMemberFormSheet(
                    context,
                    appUser: owner,
                    repository: repo,
                  ),
                  child: const Text('Open Add'),
                ),
                TextButton(
                  onPressed: () => showMemberFormSheet(
                    context,
                    appUser: owner,
                    repository: repo,
                    prefill: const {
                      'id': 71,
                      'name': 'Member Priya',
                      'email': 'priya@example.test',
                      'member_profile': {
                        'branch_id': 20,
                        'assigned_trainer_user_id': 61,
                        'membership_status': 'active',
                        'experience_level': 'advanced',
                        'fitness_goal': 'Strength',
                      },
                    },
                  ),
                  child: const Text('Open Edit'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Existing user'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(
          TextField,
          'Find existing Gym Atlas user',
        ),
      ),
      'existing.member@example.test',
    );
    await tester.tap(find.byTooltip('Search eligible users'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('Existing Athlete')),
      findsOneWidget,
    );
    await tester.tap(find.text('Link member account'));
    await tester.pumpAndSettle();
    expect(repo.createdMember, containsPair('existing_user_id', 94));
    expect(repo.createdMember!.containsKey('email'), isFalse);

    await tester.tap(find.text('Open Edit'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Close edit member'), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: sheet,
        matching: find.widgetWithText(TextFormField, 'Full name'),
      ),
      'Priya Updated',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(repo.updatedMemberId, 71);
    expect(repo.updatedMember, containsPair('name', 'Priya Updated'));
    expect(repo.updatedMember, containsPair('experience_level', 'advanced'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Payments and Dues workspace renders compact summary, 3-pill tabs, filter sheet, ledger, and Collect Payment sheet',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _BillingWorkspaceTestRepository();
      final owner = AppUser.fromJson({
        'id': 1,
        'name': 'Gym Owner',
        'email': 'owner@gymatlas.in',
        'is_active': true,
        'active_role': 'gym_owner',
        'roles': ['gym_owner'],
        'permissions': [
          'gym.view',
          'member.view',
          'payment.view',
          'payment.manage',
          'collect_payment',
        ],
        'gyms': [
          {'id': 10, 'name': 'Iron Temple'},
        ],
      });
      final session = SessionController()..user = owner;

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Payments',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Pending dues'), findsOneWidget);
      expect(find.text('Overdue'), findsWidgets);
      expect(find.text('Due members'), findsOneWidget);
      expect(find.text('Recorded payments'), findsOneWidget);
      expect(find.text('Aarav Payment'), findsOneWidget);
      expect(find.byType(AttendanceMemberAvatar), findsAtLeastNWidgets(1));

      // Filter sheet opens with Payment filters.
      await tester.tap(find.byTooltip('Billing filters'));
      await tester.pumpAndSettle();
      expect(find.text('Payment filters'), findsOneWidget);
      await tester.tap(find.text('UPI').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(repo.lastPaymentsQuery, containsPair('payment_mode', 'upi'));

      // Reset filters then switch to Dues tab and collect payment on card.
      await tester.tap(find.text('Reset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dues').first);
      await tester.pumpAndSettle();
      expect(find.text('Outstanding dues'), findsOneWidget);
      expect(find.text('Neha Due'), findsOneWidget);
      expect(find.byType(AttendanceMemberAvatar), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Collect payment').first);
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(find.byTooltip('Close collect payment'), findsOneWidget);

      final sheetScroll = find
          .descendant(
            of: sheet,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      await tester.scrollUntilVisible(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Amount (Rs)'),
        ),
        140,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Amount (Rs)'),
        ),
        '1500',
      );
      await tester.tap(find.descendant(of: sheet, matching: find.text('UPI')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: sheet,
          matching: find.text('Record payment'),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.collectedPaymentPayload, isNotNull);
      expect(repo.collectedPaymentPayload, containsPair('member_id', 20));
      expect(
        repo.collectedPaymentPayload,
        containsPair('member_membership_id', 209),
      );
      expect(repo.collectedPaymentPayload, containsPair('amount', 1500));
      expect(repo.collectedPaymentPayload, containsPair('payment_mode', 'upi'));

      // Switch to Ledger tab and inspect summary + entries.
      await tester.tap(find.text('Ledger').first);
      await tester.pumpAndSettle();
      expect(find.text('Finance ledger'), findsOneWidget);
      expect(find.text('Equipment Service'), findsOneWidget);
      expect(find.text('Inflow'), findsOneWidget);
      expect(find.text('Outflow'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Custom Fees workspace renders summary strip, pill tabs, filters, breakdown sheet, and override form sheet',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _CustomFeesWorkspaceTestRepository();
      final owner = AppUser.fromJson({
        'id': 1,
        'name': 'Gym Owner',
        'email': 'owner@gymatlas.in',
        'is_active': true,
        'active_role': 'gym_owner',
        'roles': ['gym_owner'],
        'permissions': [
          'gym.view',
          'member.view',
          'payment.manage',
          'edit_custom_fee',
        ],
        'gyms': [
          {'id': 10, 'name': 'Iron Temple'},
        ],
      });
      final session = SessionController()..user = owner;

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Custom Fees',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('Overrides'), findsWidgets);
      expect(find.text('With dues'), findsWidgets);
      expect(find.text('Audit log'), findsNothing);
      expect(find.text('PT add-ons'), findsOneWidget);
      expect(find.text('Custom fee overrides'), findsOneWidget);
      expect(find.textContaining('overridden memberships'), findsNothing);
      expect(find.text('Vikram Override'), findsOneWidget);
      expect(find.byType(AttendanceMemberAvatar), findsAtLeastNWidgets(1));
      final mainScroll = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Priya Settled'),
        220,
        scrollable: mainScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Priya Settled'), findsOneWidget);
      await tester.drag(mainScroll, const Offset(0, 400));
      await tester.pumpAndSettle();

      // Filter by With dues tab shows only Vikram Override.
      await tester.tap(find.text('With dues').last);
      await tester.pumpAndSettle();
      expect(find.text('Vikram Override'), findsOneWidget);
      expect(find.text('Priya Settled'), findsNothing);

      // Back to Overrides, test Apply custom fee opens AttendanceMemberList picker.
      await tester.tap(find.text('Overrides').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply custom fee'));
      await tester.pumpAndSettle();
      expect(find.text('Search members'), findsOneWidget);
      expect(find.byType(AttendanceMemberList), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AttendanceMemberList),
          matching: find.text('Vikram Override'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceMemberField), findsOneWidget);
      // Tapping AttendanceMemberField switches back to AttendanceMemberList.
      await tester.tap(find.byType(AttendanceMemberField));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceMemberList), findsOneWidget);
      await tester.tap(find.byTooltip('Close custom fee override'));
      await tester.pumpAndSettle();

      // Inspect Fee breakdown sheet (with avatar) -> open Adjust fee sheet.
      await tester.tap(find.text('Vikram Override'));
      await tester.pumpAndSettle();
      expect(find.text('Fee breakdown'), findsOneWidget);
      expect(find.text('Pricing ledger'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(AttendanceMemberAvatar),
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Adjust fee'));
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(find.byTooltip('Close custom fee override'), findsOneWidget);
      final sheetScroll = find
          .descendant(
            of: sheet,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      await tester.scrollUntilVisible(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'PT custom trainer fee (Rs)'),
        ),
        160,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'PT custom trainer fee (Rs)'),
        ),
        '1800',
      );
      await tester.scrollUntilVisible(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Reason'),
        ),
        140,
        scrollable: sheetScroll,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: sheet,
          matching: find.widgetWithText(TextFormField, 'Reason'),
        ),
        'Updated PT fee package',
      );

      await tester.tap(find.text('Save fee override'));
      await tester.pumpAndSettle();

      expect(repo.savedMemberId, 30);
      expect(repo.savedPayload, containsPair('pt_custom_fee', 1800));
      expect(
        repo.savedPayload,
        containsPair('custom_fee_reason', 'Updated PT fee package'),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Side navigation drawer renders summary chips across overview, section items, and account rows',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _NavDrawerSummaryTestRepository();
      final owner = AppUser.fromJson({
        'id': 1,
        'name': 'Gym Owner',
        'email': 'owner@gymatlas.in',
        'is_active': true,
        'active_role': 'gym_owner',
        'roles': ['gym_owner', 'trainer'],
        'permissions': [
          'gym.view',
          'member.view',
          'trainer.view',
          'staff.view',
          'trial.view',
          'membership.view',
          'membership_plan.manage',
          'payment.view',
          'edit_custom_fee',
          'attendance.view',
          'event.view',
          'diet.view',
          'rewards.view',
          'biometric.view',
          'announcement.view',
          'communication.view',
          'report.view',
          'setting.manage',
          'audit.view',
        ],
        'gyms': [
          {'id': 10, 'name': 'Iron Temple'},
        ],
        'branches': [
          {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
          {'id': 21, 'name': 'North Branch', 'gym_id': 10},
        ],
      });
      final session = SessionController()..user = owner;

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();

      final drawer = find.byKey(const ValueKey('admin-side-nav'));
      final drawerScroll = find
          .descendant(
            of: find.byKey(const ValueKey('admin-side-nav-scroll')),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(drawer, findsOneWidget);

      // Overview & People section chips.
      expect(find.descendant(of: drawer, matching: find.text('32 active')), findsWidgets);
      expect(find.descendant(of: drawer, matching: find.text('6 active')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('5 active')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('3 pending')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('2 live')), findsOneWidget);

      // Scroll through Membership & billing and Gym operations.
      await tester.scrollUntilVisible(
        find.descendant(of: drawer, matching: find.text('Rs 2k overdue')),
        220,
        scrollable: drawerScroll,
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: drawer, matching: find.text('Rs 45k')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('Rs 2k overdue')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('4 in gym')), findsOneWidget);

      final account = find.descendant(of: drawer, matching: find.text('Account & privacy'));
      await tester.scrollUntilVisible(account, 240, scrollable: drawerScroll);
      await tester.pumpAndSettle();
      expect(account, findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('KPIs')), findsOneWidget);
      expect(find.descendant(of: drawer, matching: find.text('Audit Logs')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Memberships workspace renders summary strip, pill tabs, avatars, detail sheet, lifecycle actions, and assign sheet on 360px screen',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _MembershipsWorkspaceTestRepository();
      final owner = AppUser.fromJson({
        'id': 1,
        'name': 'Gym Owner',
        'email': 'owner@gymatlas.in',
        'is_active': true,
        'active_role': 'gym_owner',
        'roles': ['gym_owner'],
        'permissions': [
          'gym.view',
          'member.view',
          'membership.view',
          'membership.manage',
          'payment.manage',
          'edit_custom_fee',
        ],
        'gyms': [
          {'id': 10, 'name': 'Iron Temple'},
        ],
      });
      final session = SessionController()..user = owner;

      await tester.pumpWidget(
        ChangeNotifierProvider<SessionController>.value(
          value: session,
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AdminShellScreen(
              repository: repo,
              initialDestinationTitle: 'Memberships',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('All'), findsWidgets);
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Expiring'), findsWidgets);
      expect(find.text('Expired'), findsWidgets);
      expect(find.text('All memberships'), findsOneWidget);
      expect(find.text('Rohan Active'), findsOneWidget);
      expect(find.byType(AttendanceMemberAvatar), findsAtLeastNWidgets(1));

      final pillTabs = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == 'AtlasPillTabBar',
      );

      // Filter by Expiring tab shows only Meera Expiring.
      await tester.tap(
        find.descendant(of: pillTabs, matching: find.text('Expiring')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Meera Expiring'), findsOneWidget);
      expect(find.text('Rohan Active'), findsNothing);

      // Filter by Expired tab shows only genuinely unrenewed Kabir Expired (hides Vikram's renewed old cycle).
      await tester.tap(
        find.descendant(of: pillTabs, matching: find.text('Expired')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kabir Expired'), findsOneWidget);
      expect(find.text('Meera Expiring'), findsNothing);
      expect(find.text('Vikram Renewed'), findsNothing);

      // Back to All -> tap Rohan Active to open detail sheet with commission allocations, then Extend.
      await tester.tap(
        find.descendant(of: pillTabs, matching: find.text('All')),
      );
      await tester.pumpAndSettle();
      final mainScroll = find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Old Monthly Cycle · North Branch'),
        220,
        scrollable: mainScroll,
      );
      await tester.pumpAndSettle();
      expect(find.text('Renewed'), findsOneWidget);
      await tester.tap(find.text('Old Monthly Cycle · North Branch'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('already been renewed into a newer membership'),
        findsOneWidget,
      );
      expect(find.text('Extend'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Rohan Active'),
        -220,
        scrollable: mainScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rohan Active'));
      await tester.pumpAndSettle();
      expect(find.text('Membership overview'), findsOneWidget);
      expect(find.text('Commission allocations'), findsOneWidget);
      expect(find.text('Coach Vikram'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Extend'),
        180,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Extend'));
      await tester.pumpAndSettle();
      expect(find.text('Extend validity'), findsOneWidget);
      await tester.tap(find.text('+15 days'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Extend membership'));
      await tester.pumpAndSettle();
      expect(repo.extendedMembershipId, 501);
      expect(repo.extendedPayload, containsPair('extra_days', 15));

      // Open Assign membership sheet with AttendanceMemberList picker and submit.
      await tester.scrollUntilVisible(
        find.text('Assign membership'),
        -220,
        scrollable: mainScroll,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Assign membership'));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceMemberList), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AttendanceMemberList),
          matching: find.text('Meera Expiring'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceMemberField), findsOneWidget);
      expect(find.text('Current active membership'), findsOneWidget);
      expect(find.text('Queue next cycle'), findsOneWidget);
      expect(find.text('Replace current'), findsOneWidget);

      await tester.tap(find.text('Schedule next cycle'));
      await tester.pumpAndSettle();
      expect(repo.assignedMemberId, 31);
      expect(repo.assignedPayload, containsPair('membership_plan_id', 901));
      expect(repo.assignedPayload, containsPair('joining_fee_waived', true));
      expect(repo.assignedPayload, containsPair('start_date', repo.dateStr(4)));
      expect(repo.assignedPayload!.containsKey('replace_existing'), isFalse);

      // Re-open Assign membership, switch to Replace current, and verify replace_existing: true.
      await tester.tap(find.text('Assign membership'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AttendanceMemberList),
          matching: find.text('Meera Expiring'),
        ),
      );
      await tester.pumpAndSettle();
      final replacePill = find.text('Replace current');
      await tester.ensureVisible(replacePill);
      await tester.pumpAndSettle();
      await tester.tap(replacePill);
      await tester.pumpAndSettle();
      expect(find.textContaining('Cancels current plan'), findsOneWidget);
      await tester.tap(find.text('Replace & assign'));
      await tester.pumpAndSettle();
      expect(repo.assignedMemberId, 31);
      expect(repo.assignedPayload, containsPair('replace_existing', true));
      expect(repo.assignedPayload, containsPair('start_date', repo.dateStr(0)));
      expect(tester.takeException(), isNull);
    },
  );
}

class _TrialRequestsTestRepository extends _FakeAdminRepository {
  int? acceptedTrialId;
  (int, int?)? assignedTrainerCall;
  int? convertedTrialId;

  final List<Map<String, dynamic>> _trials = [
    {
      'id': 101,
      'name': 'Kavya Trial',
      'phone': '+91 98111 22334',
      'email': 'kavya@example.com',
      'preferred_date': '2026-12-09',
      'preferred_time': '07:30',
      'status': 'pending',
      'can_convert': true,
      'branch_id': 20,
      'branch': {'id': 20, 'name': 'Downtown Branch'},
      'notes': 'Interested in morning strength sessions',
    },
    {
      'id': 102,
      'name': 'Arjun Converted',
      'phone': '+91 98222 33445',
      'email': 'arjun@example.com',
      'preferred_date': '2026-12-05',
      'preferred_time': '18:00',
      'status': 'converted',
      'member_id': 31,
      'branch_id': 20,
      'branch': {'id': 20, 'name': 'Downtown Branch'},
      'assigned_trainer': {'id': 61, 'name': 'Coach Asha'},
    },
  ];

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/branches') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
          {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/trainers') {
      return const PaginatedResponse(
        items: [
          {'id': 61, 'name': 'Coach Asha', 'email': 'asha@example.com'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      );
    }
    if (path == '/gym/trial-requests') {
      return PaginatedResponse(
        items: _trials.map((e) => Map<String, dynamic>.from(e)).toList(),
        currentPage: 1,
        lastPage: 1,
        total: _trials.length,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<Map<String, dynamic>> acceptGymTrialRequest(
    int trialRequestId, {
    String? notes,
  }) async {
    acceptedTrialId = trialRequestId;
    final idx = _trials.indexWhere((t) => t['id'] == trialRequestId);
    if (idx >= 0) {
      _trials[idx] = {..._trials[idx], 'status': 'accepted'};
    }
    return _trials[idx];
  }

  @override
  Future<Map<String, dynamic>> assignGymTrialTrainer(
    int trialRequestId, {
    int? assignedTrainerId,
    String? notes,
  }) async {
    assignedTrainerCall = (trialRequestId, assignedTrainerId);
    final idx = _trials.indexWhere((t) => t['id'] == trialRequestId);
    if (idx >= 0) {
      _trials[idx] = {
        ..._trials[idx],
        'assigned_trainer_id': assignedTrainerId,
        'assigned_trainer': assignedTrainerId == 61
            ? {'id': 61, 'name': 'Coach Asha'}
            : null,
      };
    }
    return _trials[idx];
  }

  @override
  Future<Map<String, dynamic>> convertGymTrialRequest(
    int trialRequestId,
    Map<String, dynamic> payload,
  ) async {
    convertedTrialId = trialRequestId;
    final idx = _trials.indexWhere((t) => t['id'] == trialRequestId);
    if (idx >= 0) {
      _trials[idx] = {..._trials[idx], 'status': 'converted', 'member_id': 88};
    }
    return {
      'member': {'id': 88, 'name': payload['name'] ?? 'Kavya Trial'},
    };
  }
}

class _StaffWorkspaceTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? createdStaffPayload;

  final List<Map<String, dynamic>> _staff = [
    {
      'id': 51,
      'name': 'Priya Desk',
      'email': 'priya@gymatlas.in',
      'phone': '9876500011',
      'role': 'gym_staff',
      'roles': ['gym_staff'],
      'is_active': true,
      'branches': [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      ],
      'custom_permissions': ['manage_members', 'manage_attendance'],
    },
    {
      'id': 52,
      'name': 'Rohan Manager',
      'email': 'rohan@gymatlas.in',
      'phone': '9876500022',
      'role': 'branch_manager',
      'roles': ['branch_manager'],
      'is_active': true,
      'branches': [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
        {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
      ],
      'custom_permissions': ['view_reports'],
    },
  ];

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/branches') {
      final branches = [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
        {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
      ];
      return PaginatedResponse(
        items: branches,
        currentPage: 1,
        lastPage: 1,
        total: branches.length,
      );
    }
    if (path == '/gym/staff') {
      return PaginatedResponse(
        items: List<Map<String, dynamic>>.from(_staff),
        currentPage: 1,
        lastPage: 1,
        total: _staff.length,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<void> createStaff(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) async {
    createdStaffPayload = Map<String, dynamic>.from(payload);
    _staff.insert(0, {
      'id': 53,
      'name': payload['name'],
      'email': payload['email'],
      'role': payload['role'],
      'roles': [payload['role']],
      'is_active': true,
      'branch_ids': payload['branch_ids'] ?? const [],
      'custom_permissions': payload['custom_permissions'] ?? const [],
    });
  }
}

class _FakePhotoPicker extends AdminPhotoPicker {
  @override
  Future<List<Uint8List>> pickMany({int limit = 10}) async => const [];
}

Future<void> _pumpTrainerWorkspace(
  WidgetTester tester,
  _TrainerWorkspaceTestRepository repository, {
  AppUser? user,
  double textScale = 1,
}) async {
  final session = SessionController()..user = user ?? _ownerUser();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: session,
      child: MaterialApp(
        theme: AppTheme.build(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AdminShellScreen(
          repository: repository,
          initialDestinationTitle: 'Trainers',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _TrainerWorkspaceTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? createdTrainer;
  Map<String, dynamic>? updatedTrainer;
  int? updatedTrainerId;
  int? releasedTrainerId;
  Map<String, dynamic>? assignmentQuery;
  (int, List<int>)? assignment;

  static const _asha = {
    'id': 61,
    'name': 'Coach Asha',
    'email': 'asha@example.test',
    'is_active': true,
    'assigned_members_count': 1,
    'trainer_profile': {
      'branch_id': 20,
      'is_active': true,
      'primary_specialization': 'Strength',
      'specializations': ['Strength', 'Conditioning'],
      'experience_years': 6,
    },
  };
  static const _currentClient = {
    'id': 241,
    'name': 'Current Client',
    'member_profile': {
      'branch_id': 20,
      'assigned_trainer_user_id': 61,
      'membership_status': 'active',
    },
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    final List<Map<String, dynamic>> items;
    switch (path) {
      case '/gym/trainers':
        items = [
          if (releasedTrainerId == null) _asha,
          {
            'id': 62,
            'name': 'Coach Nikhil',
            'email': 'nikhil@example.test',
            'is_active': true,
            'assigned_members_count': 0,
            'trainer_profile': {
              'branch_id': 21,
              'is_active': false,
              'primary_specialization': 'Mobility',
            },
          },
        ];
      case '/gym/branches':
        items = [
          {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
          {'id': 21, 'name': 'Westside Branch', 'gym_id': 10},
        ];
      case '/gym/members':
        assignmentQuery = queryParameters;
        items = [
          for (var i = 0; i < 240; i++)
            {'id': i + 1, 'name': 'Gym Member $i', 'branch_id': 20},
          _currentClient,
          {
            'id': 242,
            'name': 'Transfer Candidate',
            'phone': '+91 98765 43222',
            'member_profile': {
              'branch_id': 20,
              'assigned_trainer_user_id': 62,
              'membership_status': 'active',
            },
          },
          {'id': 243, 'name': 'Other Branch Member', 'branch_id': 21},
        ];
      default:
        return super.fetchCollection(
          path,
          page: page,
          perPage: perPage,
          queryParameters: queryParameters,
        );
    }
    return PaginatedResponse(
      items: items,
      currentPage: 1,
      lastPage: 1,
      total: items.length,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchTrainerDetailWithMeta(
    int trainerId,
  ) async => {
    ..._asha,
    'assigned_members': [_currentClient],
    'performance_snapshot': {
      'monthly_attendance_count': 7,
      'members_with_attendance': 1,
    },
    'activity_timeline': [
      {
        'title': 'Updated coaching assignment',
        'changed_by': 'Gym Owner',
        'occurred_at': '2026-12-07T09:00:00Z',
      },
    ],
  };

  @override
  Future<void> assignTrainerMembers(int trainerId, List<int> memberIds) async {
    assignment = (trainerId, memberIds);
  }

  @override
  Future<void> deactivateTrainer(int trainerId) async {
    releasedTrainerId = trainerId;
  }

  @override
  Future<List<Map<String, dynamic>>> searchEligibleUsers({
    required String targetType,
    required String query,
  }) async => [
    if (targetType == 'trainer' && query == 'existing@example.test')
      {'id': 63, 'name': 'Existing Coach', 'email': query},
  ];

  @override
  Future<void> createTrainer(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) async {
    createdTrainer = payload;
  }

  @override
  Future<void> updateTrainer(
    int trainerId,
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) async {
    updatedTrainerId = trainerId;
    updatedTrainer = payload;
  }
}

class _MemberWorkspaceTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? query;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/members') query = queryParameters;
    final List<Map<String, dynamic>> items = switch (path) {
      '/gym/members' => [
        {
          'id': 71,
          'name': 'Member Priya',
          'email': 'priya@example.test',
          'member_profile': {
            'branch_id': 20,
            'assigned_trainer_user_id': 8,
            'membership_status': 'active',
            'membership_expires_on': '2026-12-16',
          },
          'engagement_score': {'days_since_last_check_in': 1},
        },
      ],
      '/gym/branches' => [{'id': 20, 'name': 'Downtown Branch'}],
      '/gym/trainers' => [{'id': 8, 'name': 'Coach Sameer'}],
      '/gym/membership-plans' => [{'id': 4, 'name': 'Strength Monthly'}],
      _ => [],
    };
    return PaginatedResponse(
      items: items,
      currentPage: page,
      lastPage: page,
      total: items.length,
    );
  }
}

class _MemberSheetTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? createdMember;
  Map<String, dynamic>? updatedMember;
  int? updatedMemberId;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    final List<Map<String, dynamic>> items = switch (path) {
      '/gym/branches' => [
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      ],
      '/gym/trainers' => [
        {'id': 61, 'name': 'Coach Asha'},
      ],
      _ => [],
    };
    return PaginatedResponse(
      items: items,
      currentPage: page,
      lastPage: page,
      total: items.length,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> searchEligibleUsers({
    required String targetType,
    required String query,
    int? branchId,
  }) async {
    return const [
      {
        'id': 94,
        'name': 'Existing Athlete',
        'email': 'existing.member@example.test',
        'phone': '+91 98765 43210',
      },
    ];
  }

  @override
  Future<void> createMember(
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) async {
    createdMember = Map<String, dynamic>.from(payload);
  }

  @override
  Future<void> updateMember(
    int memberId,
    Map<String, dynamic> payload, {
    Uint8List? profilePhotoBytes,
  }) async {
    updatedMemberId = memberId;
    updatedMember = Map<String, dynamic>.from(payload);
  }
}

class _BillingWorkspaceTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? lastPaymentsQuery;
  Map<String, dynamic>? collectedPaymentPayload;

  @override
  Future<Map<String, dynamic>> fetchGymPaymentReports({
    Map<String, dynamic>? queryParameters,
  }) async => {
    'pending_dues': 4500,
    'overdue_dues': 1500,
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymPayments({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async {
    lastPaymentsQuery = queryParameters;
    return const PaginatedResponse(
      items: [
        {
          'id': 501,
          'member_id': 21,
          'member': {'id': 21, 'name': 'Aarav Payment'},
          'membership': {
            'id': 301,
            'membership_plan': {'id': 4, 'name': 'Strength Monthly'},
          },
          'branch': {'id': 20, 'name': 'Downtown Branch'},
          'amount': 2499,
          'payment_mode': 'upi',
          'payment_status': 'paid',
          'status': 'recorded',
          'payment_date': '2026-12-06',
          'receipt_number': 'RCP-501',
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 1,
    );
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymDues({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async => const PaginatedResponse(
    items: [
      {
        'id': 209,
        'member_id': 20,
        'member': {'id': 20, 'name': 'Neha Due'},
        'membership_plan': {'id': 4, 'name': 'Quarterly PT'},
        'branch': {'id': 20, 'name': 'Downtown Branch'},
        'final_payable_amount': 5000,
        'amount_paid': 3500,
        'due_amount': 1500,
        'payment_status': 'overdue',
        'due_date': '2026-12-01',
      },
    ],
    currentPage: 1,
    lastPage: 1,
    total: 1,
  );

  @override
  Future<Map<String, dynamic>> fetchMembershipDetail(int membershipId) async => {
    'member_membership': {
      'id': membershipId,
      'member': {'id': 20, 'name': 'Neha Due'},
      'membership_plan': {'id': 4, 'name': 'Quarterly PT'},
      'final_payable_amount': 5000,
      'amount_paid': 3500,
      'due_amount': 1500,
    },
  };

  @override
  Future<List<Map<String, dynamic>>> fetchPaymentHistory(
    int membershipId,
  ) async => const [];

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/members') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Neha Due'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<void> collectGymPayment(Map<String, dynamic> payload) async {
    collectedPaymentPayload = Map<String, dynamic>.from(payload);
  }

  @override
  Future<Map<String, dynamic>> fetchGymLedgerEntriesWithMeta({
    int page = 1,
    int perPage = 20,
    Map<String, dynamic>? queryParameters,
  }) async => {
    'page': const PaginatedResponse<Map<String, dynamic>>(
      items: [
        {
          'id': 701,
          'title': 'Equipment Service',
          'category': 'Maintenance',
          'entry_type': 'expense',
          'direction': 'outflow',
          'status': 'posted',
          'amount': 3200,
          'running_balance': 42000,
          'occurred_at': '2026-12-06T10:00:00Z',
          'branch': {'id': 20, 'name': 'Downtown Branch'},
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 1,
    ),
    'summary': {'inflow': 45200, 'outflow': 3200, 'net': 42000},
  };
}

class _CustomFeesWorkspaceTestRepository extends _FakeAdminRepository {
  int? savedMemberId;
  Map<String, dynamic>? savedPayload;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/branches') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Downtown Branch'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      );
    }
    if (path == '/gym/members') {
      return const PaginatedResponse(
        items: [
          {
            'id': 30,
            'name': 'Vikram Override',
            'email': 'vikram@example.test',
            'phone': '+91 98111 11111',
            'member_profile': {'membership_status': 'active'},
          },
          {
            'id': 31,
            'name': 'Priya Settled',
            'email': 'priya@example.test',
            'member_profile': {'membership_status': 'active'},
          },
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/custom-fees') {
      return const PaginatedResponse(
        items: [
          {
            'id': 310,
            'member_id': 30,
            'branch_id': 20,
            'member': {'id': 30, 'name': 'Vikram Override'},
            'membership_plan': {'id': 4, 'name': 'Strength Monthly'},
            'branch': {'id': 20, 'name': 'Downtown Branch'},
            'default_plan_price': 2500,
            'custom_fee_enabled': true,
            'custom_fee_amount': 2000,
            'discount_type': 'fixed',
            'discount_amount': 200,
            'joining_fee_waived': true,
            'pt_custom_fee': 1500,
            'final_payable_amount': 3300,
            'amount_paid': 2000,
            'due_amount': 1300,
            'custom_fee_reason': 'Corporate bundle discount',
            'latest_custom_fee_audit_log': {'changed_by_name': 'Gym Owner'},
          },
          {
            'id': 311,
            'member_id': 31,
            'branch_id': 20,
            'member': {'id': 31, 'name': 'Priya Settled'},
            'membership_plan': {'id': 5, 'name': 'Yearly Pro'},
            'branch': {'id': 20, 'name': 'Downtown Branch'},
            'default_plan_price': 15000,
            'custom_fee_enabled': true,
            'custom_fee_amount': 13500,
            'pt_custom_fee': 0,
            'final_payable_amount': 13500,
            'amount_paid': 13500,
            'due_amount': 0,
            'custom_fee_reason': 'Annual renewal loyalty pricing',
          },
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCustomFeeAuditLogs({
    int? branchId,
    int? memberId,
  }) async => const [
    {
      'id': 901,
      'member_id': 30,
      'member_membership_id': 310,
      'member': {'id': 30, 'name': 'Vikram Override'},
      'membership_plan_name': 'Strength Monthly',
      'changed_by_name': 'Gym Owner',
      'reason': 'Corporate bundle discount',
      'changed_at': '2026-12-06T09:00:00Z',
      'old_values': <dynamic>[],
      'new_values': {'final_payable_amount': 3300, 'pt_custom_fee': 1500},
    },
  ];

  @override
  Future<Map<String, dynamic>> fetchMemberCustomFee(
    int memberId, {
    int? membershipId,
  }) async => {
    'member': {'id': memberId, 'name': 'Vikram Override'},
    'can_edit_custom_fee': true,
    'selected_membership_id': 310,
    'memberships': [
      {
        'id': 310,
        'status': 'active',
        'membership_plan': {'id': 4, 'name': 'Strength Monthly'},
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> fetchMembershipDetail(int membershipId) async => {
    'member_membership': {
      'id': membershipId,
      'default_plan_price': 2500,
      'custom_fee_enabled': true,
      'custom_fee_amount': 2000,
      'discount_type': 'fixed',
      'discount_amount': 200,
      'joining_fee_waived': true,
      'pt_custom_fee': 1500,
      'final_payable_amount': 3300,
      'amount_paid': 2000,
      'due_amount': 1300,
      'custom_fee_reason': 'Corporate bundle discount',
      'membership_plan': {'id': 4, 'name': 'Strength Monthly', 'plan_price': 2500},
    },
    'custom_fee_audit_logs': const [],
  };

  @override
  Future<void> updateMemberCustomFee(
    int memberId,
    Map<String, dynamic> payload,
  ) async {
    savedMemberId = memberId;
    savedPayload = Map<String, dynamic>.from(payload);
  }
}

class _BranchWorkspaceTestRepository extends _FakeAdminRepository {
  static const _north = {
    'id': 21,
    'name': 'North Branch',
    'city': 'Pune',
    'status': 'inactive',
    'address_line': '21 Hill Road',
    'opening_time': '07:00',
    'closing_time': '21:00',
    'member_profiles_count': 14,
    'trainer_profiles_count': 2,
    'today_check_ins_count': 4,
    'facilities': [{'id': 3, 'name': 'Recovery room'}],
  };

  Map<String, dynamic>? lastBranchQuery;
  Map<String, dynamic>? branchUpdate;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path != '/gym/branches') {
      return super.fetchCollection(path, page: page, perPage: perPage);
    }
    lastBranchQuery = queryParameters;
    final items = <Map<String, dynamic>>[
      if (queryParameters?['status'] != 'inactive')
        {
          'id': 20,
          'name': 'Downtown Branch',
          'status': 'active',
          'address_line': '8 Station Road',
          'member_profiles_count': 92,
          'trainer_profiles_count': 6,
          'today_check_ins_count': 20,
        },
      if (queryParameters?['search'] == null &&
          queryParameters?['status'] != 'active')
        Map<String, dynamic>.from(_north),
    ];
    return PaginatedResponse(
      items: items,
      currentPage: 1,
      lastPage: 1,
      total: items.length,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchBranchDetail(int branchId) async =>
      Map<String, dynamic>.from(_north);

  @override
  Future<Map<String, dynamic>> fetchGymProfile() async => {'id': 10};

  @override
  Future<List<Map<String, dynamic>>> fetchGymFacilities() async => [
    {'id': 3, 'name': 'Recovery room'},
  ];

  @override
  Future<void> updateBranch(int branchId, Map<String, dynamic> payload) async {
    expect(branchId, 21);
    branchUpdate = payload;
  }
}

class _PayrollWorkspaceTestRepository extends _FakeAdminRepository {
  Map<String, dynamic>? payout;
  String? requestedMonth;

  @override
  Future<Map<String, dynamic>> fetchCompensation({
    String? month,
    int? branchId,
  }) {
    requestedMonth = month ?? requestedMonth;
    return super.fetchCompensation(month: month, branchId: branchId);
  }

  @override
  Future<Map<String, dynamic>> fetchPayrollStatementDetail(
    int statementId,
  ) async {
    expect(statementId, 101);
    final data = await fetchCompensation();
    return {'statement': (data['statements'] as List).single};
  }

  @override
  Future<Map<String, dynamic>> payPayrollStatement(
    int statementId,
    Map<String, dynamic> payload,
  ) async {
    expect(statementId, 101);
    payout = payload;
    return {};
  }
}

class _NavDrawerSummaryTestRepository extends _FakeAdminRepository {
  @override
  Future<Map<String, dynamic>> fetchDashboard(
    String role, {
    int? branchId,
  }) async => {
    'total_members': 40,
    'active_members': 32,
    'total_trainers': 6,
    'pending_trial_requests': 3,
    'custom_fee_members_count': 4,
    'expiring_memberships': 5,
    'today_check_ins': 18,
    'members_in_gym_count': 4,
    'monthly_collection': 45000,
    'pending_dues': 6500,
    'overdue_dues': 2000,
    'onboarding': {'completion_percent': 85},
    'nav_summary': {
      'active_staff': 5,
      'active_enrollment_links': 2,
      'active_plans': 7,
      'active_memberships': 29,
      'open_payroll_statements': 2,
      'upcoming_events': 3,
      'active_diet_plans': 9,
      'reward_events_30d': 140,
      'biometric_devices': 1,
      'smart_hubs': 1,
      'announcements': 4,
      'campaigns': 2,
      'pending_reminders': 6,
      'public_listing_live': true,
      'public_listing_status': 'approved',
    },
  };
}

class _MembershipsWorkspaceTestRepository extends _FakeAdminRepository {
  int? extendedMembershipId;
  Map<String, dynamic>? extendedPayload;
  int? assignedMemberId;
  Map<String, dynamic>? assignedPayload;
  final List<int> cancelledMembershipIds = [];

  String dateStr(int deltaDays) {
    final dt = DateTime.now().add(Duration(days: deltaDays));
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/memberships') {
      final allItems = [
        {
          'id': 501,
          'gym_id': 10,
          'branch_id': 20,
          'member_id': 30,
          'membership_plan_id': 901,
          'status': 'active',
          'payment_status': 'partial',
          'start_date': dateStr(-15),
          'expiry_date': dateStr(45),
          'final_payable_amount': 5000,
          'amount_paid': 3000,
          'due_amount': 2000,
          'pt_custom_fee': 1000,
          'custom_fee_enabled': true,
          'member': {
            'id': 30,
            'name': 'Rohan Active',
            'email': 'rohan@example.com',
            'profile_photo_url': '',
          },
          'membership_plan': {'id': 901, 'name': 'Quarterly Gold'},
          'branch': {'id': 20, 'name': 'Downtown Branch'},
        },
        {
          'id': 502,
          'gym_id': 10,
          'branch_id': 20,
          'member_id': 31,
          'membership_plan_id': 901,
          'status': 'active',
          'payment_status': 'paid',
          'start_date': dateStr(-27),
          'expiry_date': dateStr(3),
          'final_payable_amount': 3500,
          'amount_paid': 3500,
          'due_amount': 0,
          'member': {
            'id': 31,
            'name': 'Meera Expiring',
            'email': 'meera@example.com',
          },
          'membership_plan': {'id': 901, 'name': 'Monthly Pro'},
          'branch': {'id': 20, 'name': 'Downtown Branch'},
        },
        {
          'id': 503,
          'gym_id': 10,
          'branch_id': 21,
          'member_id': 32,
          'membership_plan_id': 902,
          'status': 'expired',
          'payment_status': 'paid',
          'start_date': dateStr(-60),
          'expiry_date': dateStr(-5),
          'final_payable_amount': 2500,
          'amount_paid': 2500,
          'due_amount': 0,
          'member': {
            'id': 32,
            'name': 'Kabir Expired',
            'email': 'kabir@example.com',
          },
          'membership_plan': {'id': 902, 'name': 'Basic Starter'},
          'branch': {'id': 21, 'name': 'North Branch'},
        },
        {
          'id': 504,
          'gym_id': 10,
          'branch_id': 21,
          'member_id': 33,
          'membership_plan_id': 902,
          'status': 'expired',
          'renewed_by_membership_id': 505,
          'is_renewed': true,
          'payment_status': 'paid',
          'start_date': dateStr(-70),
          'expiry_date': dateStr(-10),
          'final_payable_amount': 2500,
          'amount_paid': 2500,
          'due_amount': 0,
          'member': {
            'id': 33,
            'name': 'Vikram Renewed',
            'email': 'vikram.renewed@example.com',
          },
          'membership_plan': {'id': 902, 'name': 'Old Monthly Cycle'},
          'branch': {'id': 21, 'name': 'North Branch'},
        },
        {
          'id': 505,
          'gym_id': 10,
          'branch_id': 21,
          'member_id': 33,
          'membership_plan_id': 901,
          'status': 'active',
          'payment_status': 'paid',
          'start_date': dateStr(-9),
          'expiry_date': dateStr(21),
          'final_payable_amount': 4000,
          'amount_paid': 4000,
          'due_amount': 0,
          'member': {
            'id': 33,
            'name': 'Vikram Active Cycle',
            'email': 'vikram.renewed@example.com',
          },
          'membership_plan': {'id': 901, 'name': 'Quarterly Gold'},
          'branch': {'id': 21, 'name': 'North Branch'},
        },
      ];
      final memberFilter = queryParameters?['member_id'] as int?;
      final filtered = memberFilter == null
          ? allItems
          : allItems.where((m) => m['member_id'] == memberFilter).toList();
      return PaginatedResponse(
        items: filtered,
        currentPage: 1,
        lastPage: 1,
        total: filtered.length,
      );
    }
    if (path == '/gym/branches') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
          {'id': 21, 'name': 'North Branch', 'gym_id': 10},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/membership-plans') {
      return const PaginatedResponse(
        items: [
          {
            'id': 901,
            'gym_id': 10,
            'name': 'Quarterly Gold',
            'plan_price': 4000,
            'joining_fee': 500,
            'duration_days': 90,
          },
          {
            'id': 902,
            'gym_id': 10,
            'name': 'Basic Starter',
            'plan_price': 2500,
            'joining_fee': 0,
            'duration_days': 30,
          },
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    if (path == '/gym/members') {
      return const PaginatedResponse(
        items: [
          {
            'id': 30,
            'name': 'Rohan Active',
            'email': 'rohan@example.com',
            'member_profile': {'branch_id': 20, 'membership_status': 'active'},
          },
          {
            'id': 31,
            'name': 'Meera Expiring',
            'email': 'meera@example.com',
            'member_profile': {'branch_id': 20, 'membership_status': 'active'},
          },
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    return super.fetchCollection(
      path,
      page: page,
      perPage: perPage,
      queryParameters: queryParameters,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchMembershipDetail(int membershipId) async => {
    'member_membership': {
      'id': membershipId,
      'commission_allocations': [
        {
          'recipient': {'id': 77, 'name': 'Coach Vikram'},
          'calculation_type': 'percentage',
          'value': 20,
          'expected_commission_amount': 200,
        },
      ],
    },
  };

  @override
  Future<void> extendMembership(
    int membershipId,
    Map<String, dynamic> payload,
  ) async {
    extendedMembershipId = membershipId;
    extendedPayload = payload;
  }

  @override
  Future<void> cancelMembership(int membershipId, {String? notes}) async {
    cancelledMembershipIds.add(membershipId);
  }

  @override
  Future<void> assignMembershipForMember(
    int memberId,
    Map<String, dynamic> payload,
  ) async {
    assignedMemberId = memberId;
    assignedPayload = payload;
  }
}

class _MemberManageTestRepository extends _MemberWorkspaceTestRepository {
  final deactivated = <int>[];
  final removed = <int>[];
  Future<void>? memberAction;
  int memberCollectionRequests = 0;
  int? assignedMemberId;
  Map<String, dynamic>? assignment;

  @override
  Future<Map<String, dynamic>> fetchGymProfile() async => {'id': 10};

  @override
  Future<Map<String, dynamic>> fetchMemberDetail(int memberId) async => {
    'member': {
      'id': memberId,
      'name': 'Member Priya',
      'email': 'priya@example.test',
      'is_active': true,
    },
    'member_profile': {'branch_id': 20, 'membership_status': 'active'},
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/members') memberCollectionRequests++;
    if (path != '/gym/membership-plans') {
      return super.fetchCollection(
        path,
        page: page,
        perPage: perPage,
        search: search,
        queryParameters: queryParameters,
      );
    }
    return const PaginatedResponse(
      items: [
        {
          'id': 4,
          'name': 'Strength Monthly',
          'branch_id': 20,
          'plan_price': 2500,
          'joining_fee': 500,
          'duration_days': 30,
        },
        {'id': 5, 'name': 'Westside Exclusive', 'branch_id': 21},
        {
          'id': 6,
          'name': 'Flex Gym-wide',
          'plan_price': 3400,
          'duration_days': 30,
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 3,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchCommissionRecipients({
    int? branchId,
  }) async => [];

  @override
  Future<void> deactivateMember(int memberId) async {
    deactivated.add(memberId);
    await memberAction;
  }

  @override
  Future<void> removeMemberFromGym(int memberId) async {
    removed.add(memberId);
    await memberAction;
  }

  @override
  Future<void> assignMembershipForMember(
    int memberId,
    Map<String, dynamic> payload,
  ) async {
    assignedMemberId = memberId;
    assignment = Map.of(payload);
  }
}

class _OperationsRosterTestRepository extends _FakeAdminRepository {
  final pages = <int>[];
  (int, int, String)? attendance;
  (int, int)? mapped;
  Map<String, dynamic>? createdDevice;
  (int, int, String)? enrollment;
  int? confirmedEnrollment;

  @override
  Future<Map<String, dynamic>> fetchMemberBiometricEnrollments(int memberId) async => {
    'branch_id': 20,
    'links': [
      if (enrollment != null)
        {
          'id': 401,
          'device_name': 'Front Desk Terminal',
          'external_user_id': '100091',
          'modalities': ['fingerprint'],
          'status': confirmedEnrollment == null ? 'pending_capture' : 'enrolled',
        },
    ],
  };

  @override
  Future<void> requestMemberBiometricEnrollment(int memberId, {
    required List<int> deviceIds,
    required List<String> modalities,
  }) async {
    enrollment = (memberId, deviceIds.single, modalities.single);
  }

  @override
  Future<void> confirmBiometricEnrollment(int linkId) async {
    confirmedEnrollment = linkId;
  }

  @override
  Future<Map<String, dynamic>> createBiometricDevice(Map<String, dynamic> payload) async {
    createdDevice = payload;
    return {
      'device': {'id': 202, 'uuid': 'new-terminal', 'adapter_key': 'generic_manual'},
      'device_secret': 'one-time-test-token',
      'event_endpoint': 'https://gym.test/api/biometric/devices/new-terminal/events',
    };
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    final items = <Map<String, dynamic>>[
      if (path == '/gym/branches')
        {'id': 20, 'name': 'Downtown Branch', 'gym_id': 10},
      if (path == '/gym/members')
        {'id': 91, 'name': 'Meera Booking', 'email': 'member@example.test'},
    ];
    return PaginatedResponse(
      items: items, currentPage: 1, lastPage: 1, total: items.length,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchGymEventsWithMeta({
    int page = 1,
    Map<String, dynamic>? filters,
  }) async {
    pages.add(page);
    return {
      'page': PaginatedResponse<Map<String, dynamic>>(
        items: [
          if (page == 1)
            {
              'id': 44, 'title': 'Morning Mobility', 'status': 'published',
              'starts_at': DateTime.now().add(const Duration(days: 3)).toIso8601String(),
              'reserved_count': 6, 'location_name': 'Studio A',
              'host_name': 'Coach Sameer', 'pricing_type': 'free',
            }
          else
            {'id': 45, 'title': 'Coach Workshop', 'status': 'draft'},
        ],
        currentPage: page, lastPage: 2, total: 2,
      ),
      'summary': {'total': 2, 'upcoming': 1, 'bookings': 6},
    };
  }

  @override
  Future<List<Map<String, dynamic>>> fetchGymEventRoster(int eventId) async => [
    {'id': 501, 'attendee_name': 'Meera Booking', 'status': 'reserved'},
  ];

  @override
  Future<void> updateGymEventAttendance(
    int eventId,
    int bookingId, {
    required String status,
  }) async {
    attendance = (eventId, bookingId, status);
  }

  @override
  Future<Map<String, dynamic>> fetchBiometricDevices() async => {
    'adapters': {
      'generic_manual': {'label': 'Manual connector', 'modalities': ['fingerprint']},
    },
    'devices': [
      {
        'id': 201, 'name': 'Front Desk Terminal', 'branch_id': 20,
        'branch_name': 'Downtown Branch', 'is_active': true,
        'adapter_key': 'generic_manual', 'status': 'online',
        'modalities': ['fingerprint'], 'member_links_count': 14,
        'setup': {'event_endpoint': 'https://gym.test/api/biometric/devices/demo/events'},
      },
    ],
    'recent_events': [
      {
        'id': 301, 'member_name': 'Matched Member', 'member_id': 71,
        'external_user_id': '0021', 'status': 'accepted',
        'device_name': 'Front Desk Terminal', 'branch_id': 20,
      },
      if (mapped == null)
        {
          'id': 302, 'external_user_id': '0091', 'status': 'unmatched',
          'modality': 'fingerprint', 'device_name': 'Front Desk Terminal',
          'branch_id': 20,
        },
    ],
  };

  @override
  Future<Map<String, dynamic>> resolveBiometricDeviceEvent(
    int eventId, {
    required int memberId,
  }) async {
    mapped = (eventId, memberId);
    return {};
  }
}

class _RewardsRosterTestRepository extends _FakeAdminRepository {
  @override
  Future<Map<String, dynamic>> fetchRewardGoals(int gymId) async => {
    'goals': [],
    'global_goals': [],
  };

  @override
  Future<Map<String, dynamic>> fetchRewardOverview(int gymId) async => {
    ...await super.fetchRewardOverview(gymId),
    'enabled': true,
    'branches': [
      {'id': 20, 'name': 'Downtown Branch', 'weekly_off': ['sunday']},
    ],
  };
}

class _RichRewardsTestRepository extends _RewardsRosterTestRepository {
  String? lastLedgerSourceType;

  @override
  Future<Map<String, dynamic>> fetchRewardOverview(int gymId) async {
    final base = await super.fetchRewardOverview(gymId);
    final summary = Map<String, dynamic>.from(base['summary'] as Map);
    summary['pending_claims'] = 1;
    return {
      ...base,
      'awards_this_month': 4,
      'award_limit': 50,
      'monthly_member_limit': 100,
      'summary': summary,
      'conversions': [
        {
          'id': 1,
          'inviter_name': 'Neha Kapoor',
          'invitee_name': 'Rohan Das',
          'awarded_at': '2026-12-01T10:00:00+05:30',
          'points_awarded': 50,
        },
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchRewardPerks(int gymId) async => {
    'pending_claims_count': 1,
    'perks': [
      {
        'id': 5,
        'title': 'Free Shake',
        'description': 'Complimentary whey shake',
        'required_points': 100,
        'claim_limit': 10,
        'claims_count': 2,
        'pending_claims_count': 1,
        'is_active': true,
      },
    ],
    'claims': [
      {
        'id': 91,
        'status': 'pending',
        'member_name': 'Aarav Shah',
        'member_email': 'aarav@example.com',
        'perk_title': 'Free Shake',
        'created_at': '2026-12-06T09:00:00+05:30',
      },
      {
        'id': 92,
        'status': 'fulfilled',
        'member_name': 'Priya Nair',
        'member_email': 'priya@example.com',
        'perk_title': 'Free Shake',
        'created_at': '2026-12-04T09:00:00+05:30',
        'fulfilled_at': '2026-12-05T11:00:00+05:30',
      },
    ],
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardLedger(
    int gymId, {
    int page = 1,
    String? sourceType,
    String? search,
  }) async {
    lastLedgerSourceType = sourceType;
    return super.fetchRewardLedger(
      gymId,
      page: page,
      sourceType: sourceType,
      search: search,
    );
  }
}

class _GoalsAdminTestRepository extends _RichRewardsTestRepository {
  Map<String, dynamic>? createdGymGoal;
  Map<String, dynamic>? createdPlatformGoal;
  ({int gymId, bool enabled})? toggledPlatformGym;

  @override
  Future<Map<String, dynamic>> fetchRewardGoals(int gymId) async => {
    'goals': [
      {
        'id': 1,
        'title': '3 Visits This Week',
        'metric_type': 'gym_visits',
        'cadence': 'weekly',
        'target_value': 3,
        'gym_points': 35,
        'is_active': true,
        'completions_count': 4,
      },
    ],
    'global_goals': [
      {
        'id': 2,
        'title': 'Platform 25k Steps',
        'metric_type': 'total_steps',
        'cadence': 'weekly',
        'target_value': 25000,
        'global_points': 25,
        'is_active': true,
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> createRewardGoal(
    int gymId,
    Map<String, dynamic> payload,
  ) async {
    createdGymGoal = payload;
    return {'id': 99, ...payload};
  }

  @override
  Future<Map<String, dynamic>> fetchPlatformRewardOverview({
    String? search,
  }) async => {
    'totals': {
      'enabled_gyms': 1,
      'active_global_goals': 1,
      'awards': 42,
      'pending_claims': 3,
    },
    'gyms': [
      {
        'id': 10,
        'name': 'Atlas Club',
        'owner_name': 'Ravi Verma',
        'gym_enabled': true,
        'gym_points': 320,
        'pending_claims': 1,
        'goals_count': 2,
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> fetchPlatformRewardGoals() async => {
    'goals': [
      {
        'id': 2,
        'title': 'Platform 25k Steps',
        'metric_type': 'total_steps',
        'cadence': 'weekly',
        'target_value': 25000,
        'global_points': 25,
        'is_active': true,
        'completions_count': 12,
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> createPlatformRewardGoal(
    Map<String, dynamic> payload,
  ) async {
    createdPlatformGoal = payload;
    return {'id': 100, ...payload};
  }

  @override
  Future<void> updatePlatformGymRewardsEnabled(
    int gymId,
    bool enabled,
  ) async {
    toggledPlatformGym = (gymId: gymId, enabled: enabled);
  }
}
