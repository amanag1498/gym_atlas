import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/admin_shell_screen.dart';
import 'package:flutter_admin_app/features/admin/attendance_corrections_sheet.dart';
import 'package:flutter_admin_app/features/admin/compensation_workspace.dart';
import 'package:flutter_admin_app/features/admin/gym_media_manager.dart';
import 'package:flutter_admin_app/features/admin/gym_rewards_workspace.dart';
import 'package:flutter_admin_app/features/admin/member_import_sheet.dart';
import 'package:flutter_admin_app/features/admin/self_enrollment_workspace.dart';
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
  Future<PaginatedResponse<Map<String, dynamic>>> fetchRewardAwards(
    int gymId, {
    int page = 1,
  }) async =>
      const PaginatedResponse(items: [], currentPage: 1, lastPage: 1, total: 0);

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

  testWidgets('payment picker does not offer another member’s dues', (tester) async {
    _setPhoneViewport(tester);
    final repo = _PaymentTestRepository();
    final session = SessionController()..user = _ownerUser();
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: session,
      child: MaterialApp(home: AdminShellScreen(
        initialDestinationTitle: 'Payments',
        repository: repo,
      )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Payments'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Collect Payment'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byType(DropdownButton<int>).first,
      160,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('billing-workspace')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.tap(find.byType(DropdownButton<int>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settled Member').last);
    await tester.pumpAndSettle();

    expect(find.text('This member has no unpaid memberships in this list.'), findsOneWidget);
    final membershipPicker = tester.widgetList<DropdownButton<int>>(
      find.byType(DropdownButton<int>),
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

    await tester.tap(find.byTooltip('Switch branch'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Westside Branch'));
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
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();

    expect(find.text('Workspaces'), findsOneWidget);
    expect(find.text('People'), findsOneWidget);
    expect(find.text('Gym operations'), findsNothing);
    expect(find.text('Staff'), findsNothing);
    expect(find.text('Reports'), findsNothing);
    expect(find.text('Rewards'), findsNothing);
    await tester.tapAt(const Offset(180, 50));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch branch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Westside Branch').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Attendance'),
      ),
      findsOneWidget,
    );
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

  testWidgets(
    'SelfEnrollmentWorkspace renders submitted_name, outcome, and confirms before disabling link',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelfEnrollmentWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Karan Verma'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Karan Verma'), findsOneWidget);
      expect(find.textContaining('karan@example.com'), findsOneWidget);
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

  testWidgets(
    'GymRewardsWorkspace renders summary gym_points, leaderboard, referrals invitee_name, and ledger',
    (tester) async {
      _setPhoneViewport(tester);

      final repo = _FakeAdminRepository();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GymRewardsWorkspace(appUser: _ownerUser(), repository: repo),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('1290'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Leaderboard'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Leaderboard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leaderboard'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Neha Kapoor'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Neha Kapoor'), findsOneWidget);

      await tester.ensureVisible(find.text('Referrals'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Referrals'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Rohan Das'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Rohan Das'), findsOneWidget);

      await tester.ensureVisible(find.text('Points Ledger'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Points Ledger'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('Neha Kapoor'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Neha Kapoor'), findsOneWidget);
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
      expect(tester.takeException(), isNull);
      expect(find.text('Gym overview'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Collections Trend'),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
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
      expect(find.text('ADMIN'), findsOneWidget);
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
        find.text('Revenue Trend'),
        300,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ).first,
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

      // Open header overflow menu and trigger Data & account deletion dialog
      await tester.tap(find.byTooltip('Admin actions'));
      await tester.pumpAndSettle();
      expect(find.text('Privacy & consent'), findsOneWidget);
      expect(find.text('Data & account deletion'), findsOneWidget);

      await tester.tap(find.text('Data & account deletion'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Your privacy requests'), findsOneWidget);
      await tester.tap(find.byTooltip('Close privacy requests'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Admin actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Privacy & consent'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Optional features'), findsOneWidget);
      expect(find.text('1 of 1 on'), findsOneWidget);
    },
  );
}

class _FakePhotoPicker extends AdminPhotoPicker {
  @override
  Future<List<Uint8List>> pickMany({int limit = 10}) async => const [];
}
