import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/diet_plans_workspace.dart';
import 'package:flutter_admin_app/features/admin/smart_attendance_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(360, 800);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

AppUser _gymOwnerUser() => const AppUser(
  id: 1,
  name: 'Owner User',
  email: 'owner@gym.test',
  avatar: null,
  activeRole: 'gym_owner',
  roles: ['gym_owner'],
  permissions: ['diet_plan.manage', 'attendance.manage'],
  isActive: true,
  gyms: [
    {
      'id': 10,
      'name': 'Atlas Main Gym',
      'branches': [
        {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch'},
        {'id': 21, 'gym_id': 10, 'name': 'Westside Branch'},
      ],
    },
  ],
  branches: [
    {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch'},
    {'id': 21, 'gym_id': 10, 'name': 'Westside Branch'},
  ],
);

AppUser _platformAdminUser() => const AppUser(
  id: 2,
  name: 'Platform Admin',
  email: 'admin@platform.test',
  avatar: null,
  activeRole: 'platform_admin',
  roles: ['platform_admin'],
  permissions: [],
  isActive: true,
  gyms: [],
  branches: [],
);

class _RedesignTestRepository extends AdminRepository {
  _RedesignTestRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  int? lastAssignedTemplateId;
  Map<String, dynamic>? lastAssignedTemplatePayload;
  Map<String, dynamic>? lastCreatedHubPayload;
  int? lastToggledHubId;
  int? lastCheckedOutVisitId;

  @override
  int? get activeGymId => 10;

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
          {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch'},
          {'id': 21, 'gym_id': 10, 'name': 'Westside Branch'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 2,
      );
    }
    return const PaginatedResponse(
      items: [],
      currentPage: 1,
      lastPage: 1,
      total: 0,
    );
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymDietPlans({
    required int gymId,
    int? branchId,
    String? status,
    int page = 1,
    int perPage = 20,
  }) async {
    final all = [
      {
        'id': 501,
        'gym_id': 10,
        'branch_id': 20,
        'member_id': 101,
        'name': 'Lean Shred 2100',
        'goal': 'Fat loss',
        'daily_calorie_target': 2100,
        'protein_target_g': 160,
        'carbs_target_g': 210,
        'fats_target_g': 65,
        'dietary_preferences': 'High protein',
        'allergies_and_restrictions': 'No peanuts',
        'notes': 'Drink 3.5L water daily.',
        'status': 'active',
        'starts_on': '2026-12-01',
        'ends_on': '2026-12-31',
        'member': {'id': 101, 'name': 'Aarav Sharma', 'email': 'aarav@gym.test'},
        'trainer': {'id': 88, 'name': 'Coach Vikram'},
        'meals': [
          {
            'id': 1,
            'name': 'Breakfast',
            'meal_type': 'breakfast',
            'scheduled_time': '08:00 AM',
            'calories': 520,
            'protein_g': 38,
            'carbs_g': 54,
            'fats_g': 14,
            'items': [
              {'id': 11, 'name': 'Oats with whey', 'quantity': '1 bowl', 'calories': 420},
            ],
          },
          {
            'id': 2,
            'name': 'Lunch',
            'meal_type': 'lunch',
            'scheduled_time': '01:30 PM',
            'calories': 740,
            'items': [
              {'id': 12, 'name': 'Grilled chicken bowl', 'quantity': '250g', 'calories': 620},
            ],
          },
        ],
      },
      {
        'id': 502,
        'gym_id': 10,
        'branch_id': 21,
        'member_id': 102,
        'name': 'Maintenance 2400',
        'goal': 'Recomposition',
        'daily_calorie_target': 2400,
        'status': 'inactive',
        'member': {'id': 102, 'name': 'Meera Nair', 'email': 'meera@gym.test'},
        'meals': const [],
      },
    ];
    final filtered = all.where((item) {
      if (branchId != null && item['branch_id'] != branchId) return false;
      if (status != null && item['status'] != status) return false;
      return true;
    }).toList();
    return PaginatedResponse(
      items: filtered,
      currentPage: 1,
      lastPage: 1,
      total: filtered.length,
    );
  }

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchPlatformDietTemplates({
    int page = 1,
    int perPage = 20,
  }) async {
    return const PaginatedResponse(
      items: [
        {
          'id': 901,
          'name': 'Global Strength 2800',
          'goal': 'Muscle gain',
          'daily_calorie_target': 2800,
          'protein_target_g': 190,
          'carbs_target_g': 320,
          'fats_target_g': 80,
          'status': 'active',
          'meals': [
            {'name': 'Breakfast', 'calories': 700, 'items': []},
          ],
        },
      ],
      currentPage: 1,
      lastPage: 1,
      total: 1,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> fetchGymDietTemplates({
    required int gymId,
    int? branchId,
  }) async => const [
    {
      'id': 901,
      'name': 'Global Strength 2800',
      'goal': 'Muscle gain',
      'daily_calorie_target': 2800,
      'protein_target_g': 190,
      'carbs_target_g': 320,
      'fats_target_g': 80,
      'status': 'active',
      'meals': [
        {'name': 'Breakfast', 'calories': 700, 'items': []},
      ],
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchGymDietMembers({
    required int gymId,
    int? branchId,
  }) async => const [
    {'id': 101, 'name': 'Aarav Sharma', 'email': 'aarav@gym.test'},
    {'id': 102, 'name': 'Meera Nair', 'email': 'meera@gym.test'},
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchGymFoodCatalog({
    String? search,
    String? category,
    bool isPlatform = false,
  }) async => const [];

  @override
  Future<List<Map<String, dynamic>>> assignGymDietTemplate(
    int templateId,
    Map<String, dynamic> payload,
  ) async {
    lastAssignedTemplateId = templateId;
    lastAssignedTemplatePayload = payload;
    return [
      {'id': 503, ...payload},
    ];
  }

  @override
  Future<Map<String, dynamic>> fetchSmartAttendanceHubs() async => {
    'hubs': [
      {
        'id': 11,
        'uuid': '8b0f9c60-4f6d-4b40-9e8d-2d5d3f73a1a1',
        'public_id': 'SAHFRONT12345678',
        'gym_id': 10,
        'branch_id': 20,
        'branch_name': 'Downtown Branch',
        'name': 'Front Desk Kiosk',
        'platform': 'android',
        'status': 'online',
        'is_active': true,
        'firmware_version': '2.4.1',
        'last_seen_at': '2026-12-07T09:30:00Z',
      },
      {
        'id': 12,
        'uuid': '9b0f9c60-4f6d-4b40-9e8d-2d5d3f73a2b2',
        'public_id': 'SAHESP3200000012',
        'gym_id': 10,
        'branch_id': 21,
        'branch_name': 'Westside Branch',
        'name': 'Back Gate Beacon',
        'platform': 'esp32',
        'status': 'pending',
        'is_active': true,
      },
    ],
  };

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchGymAttendance({
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async => const PaginatedResponse(
    items: [
      {
        'id': 701,
        'check_in_method': 'smart_attendance',
        'checked_in_at': '2026-12-07T09:00:00Z',
        'checked_out_at': null,
        'last_presence_at': '2026-12-07T09:20:00Z',
        'member': {'id': 101, 'name': 'Aarav Sharma'},
        'branch': {'id': 20, 'name': 'Downtown Branch'},
        'smart_attendance_detection': {'rssi': -61},
      },
      {
        'id': 702,
        'check_in_method': 'smart_attendance',
        'checked_in_at': '2026-12-07T06:00:00Z',
        'checked_out_at': '2026-12-07T08:00:00Z',
        'checkout_source': 'system_auto',
        'auto_checked_out': true,
        'member': {'id': 102, 'name': 'Meera Nair'},
        'branch': {'id': 21, 'name': 'Westside Branch'},
      },
    ],
    currentPage: 1,
    lastPage: 1,
    total: 2,
  );

  @override
  Future<Map<String, dynamic>> createSmartAttendanceHub(
    Map<String, dynamic> payload,
  ) async {
    lastCreatedHubPayload = payload;
    return {
      'hub': {
        'id': 13,
        'public_id': 'SAHNEWBLE0000013',
        ...payload,
      },
      'device_secret': 'one-time-hub-secret-999',
      'activation_endpoint': 'https://gym.test/api/smart-attendance/hubs/new/activate',
    };
  }

  @override
  Future<void> toggleSmartAttendanceHub(int hubId) async {
    lastToggledHubId = hubId;
  }

  @override
  Future<void> checkoutAttendanceVisit(int attendanceLogId) async {
    lastCheckedOutVisitId = attendanceLogId;
  }
}

void main() {
  testWidgets(
    'DietPlansWorkspace renders KPIs, macro cards, detail sheet, and template assignment on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _RedesignTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: DietPlansWorkspace(
              appUser: _gymOwnerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active'), findsWidgets);
      expect(find.text('Total plans'), findsOneWidget);
      expect(find.text('Templates'), findsWidgets);
      expect(find.text('Assign diet plan'), findsOneWidget);
      expect(find.text('Lean Shred 2100'), findsOneWidget);
      expect(find.text('2,100 kcal / day'), findsOneWidget);
      expect(find.text('P 160g'), findsOneWidget);
      expect(find.text('C 210g'), findsOneWidget);
      expect(find.text('F 65g'), findsOneWidget);

      await tester.tap(find.text('View meals').first);
      await tester.pumpAndSettle();
      expect(find.text('Nutrition targets'), findsOneWidget);
      expect(find.text('Meals (2)'), findsOneWidget);
      expect(find.text('Oats with whey (1 bowl)'), findsOneWidget);
      await tester.tap(find.byTooltip('Close lean shred 2100'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Filter diet plans'));
      await tester.pumpAndSettle();
      expect(find.text('Filter diet plans'), findsOneWidget);
      expect(find.text('Fat loss'), findsOneWidget);
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Templates').last);
      await tester.pumpAndSettle();
      expect(find.text('Global Strength 2800'), findsOneWidget);

      await tester.tap(find.text('Assign').first);
      await tester.pumpAndSettle();
      expect(find.text('Choose global template'), findsOneWidget);
      expect(find.text('Select members'), findsOneWidget);

      await tester.tap(find.text('Select members'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Search members'), findsOneWidget);

      await tester.tap(find.text('Aarav Sharma').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use 1 member'));
      await tester.pumpAndSettle();
      expect(find.text('Aarav Sharma'), findsOneWidget);

      await tester.tap(find.text('Assign plan').hitTestable());
      await tester.pumpAndSettle();

      expect(repo.lastAssignedTemplateId, 901);
      expect(repo.lastAssignedTemplatePayload?['member_ids'], [101]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'DietPlansWorkspace supports platform admin global templates view on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _RedesignTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: DietPlansWorkspace(
              appUser: _platformAdminUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New global template'), findsOneWidget);
      expect(find.text('Avg kcal'), findsOneWidget);
      expect(find.text('Global Strength 2800'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SmartAttendanceWorkspace renders hubs, details, register flow, and auto-checkout activity on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _RedesignTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: SmartAttendanceWorkspace(
              appUser: _gymOwnerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Online'), findsWidgets);
      expect(find.text('Smart visits'), findsOneWidget);
      expect(find.text('Register hub'), findsOneWidget);
      expect(find.text('Front Desk Kiosk'), findsOneWidget);
      expect(find.text('SAHFRONT12345678'), findsOneWidget);

      await tester.tap(find.text('Details & IDs').first);
      await tester.pumpAndSettle();
      expect(find.text('Hardware identifiers'), findsOneWidget);
      expect(find.text('Device API endpoints'), findsOneWidget);
      await tester.tap(find.byTooltip('Close front desk kiosk'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Register hub'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Hub name *'),
        'Rooftop BLE Hub',
      );
      await tester.tap(find.text('BLE Hardware').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Register hub').last);
      await tester.pumpAndSettle();

      expect(repo.lastCreatedHubPayload?['name'], 'Rooftop BLE Hub');
      expect(repo.lastCreatedHubPayload?['platform'], 'ble_hardware');
      expect(find.text('Save this hub secret'), findsOneWidget);
      expect(find.text('one-time-hub-secret-999'), findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Smart Attendance activity'), findsOneWidget);
      expect(find.text('Aarav Sharma'), findsOneWidget);
      expect(find.text('Meera Nair'), findsOneWidget);
      expect(find.text('Auto-out'), findsOneWidget);

      await tester.tap(find.text('Check out').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check out').last);
      await tester.pumpAndSettle();
      expect(repo.lastCheckedOutVisitId, 701);

      await tester.tap(find.text('How it works'));
      await tester.pumpAndSettle();
      expect(find.text('1. Register & activate a hub'), findsOneWidget);
      expect(find.text('3. Automatic 2-hour max checkout'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
