import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/gym_profile_workspace.dart';
import 'package:flutter_admin_app/features/admin/gym_reports_workspace.dart';
import 'package:flutter_admin_app/features/admin/gym_settings_workspace.dart';
import 'package:flutter_admin_app/features/admin/public_listing_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void _setPhoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(360, 800);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

AppUser _ownerUser() => const AppUser(
  id: 1,
  name: 'Owner User',
  email: 'owner@gym.test',
  avatar: null,
  activeRole: 'gym_owner',
  roles: ['gym_owner'],
  permissions: ['manage_settings', 'view_reports'],
  isActive: true,
  gyms: [
    {
      'id': 10,
      'name': 'Atlas Iron',
      'branches': [
        {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch', 'city': 'Pune'},
      ],
    },
  ],
  branches: [
    {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch', 'city': 'Pune'},
  ],
);

class _AdminPagesTestRepository extends AdminRepository {
  _AdminPagesTestRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  Map<String, dynamic>? updatedProfilePayload;
  Map<String, dynamic>? updatedListingPayload;
  Map<String, dynamic>? updatedSettingsPayload;
  String? lastReportKey;
  Map<String, dynamic>? lastReportQuery;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    String? search,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/facilities') {
      return const PaginatedResponse(
        items: [
          {'id': 1, 'name': 'Sauna'},
          {'id': 2, 'name': 'Parking'},
          {'id': 3, 'name': 'Locker Room'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 3,
      );
    }
    if (path == '/gym/branches') {
      return const PaginatedResponse(
        items: [
          {'id': 20, 'name': 'Downtown Branch', 'city': 'Pune'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      );
    }
    if (path == '/gym/trainers') {
      return const PaginatedResponse(
        items: [
          {'id': 31, 'user_id': 31, 'name': 'Coach Vikram'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
      );
    }
    if (path == '/gym/membership-plans') {
      return const PaginatedResponse(
        items: [
          {'id': 41, 'name': 'Monthly Pro'},
        ],
        currentPage: 1,
        lastPage: 1,
        total: 1,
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
  Future<Map<String, dynamic>> fetchGymProfile() async => {
    'id': 10,
    'name': 'Atlas Iron',
    'slug': 'atlas-iron',
    'description': 'Strength and conditioning studio.',
    'contact_number': '',
    'instagram_profile': '@atlasiron',
    'address_line': '14 MG Road',
    'city': 'Pune',
    'state': 'Maharashtra',
    'country': 'India',
    'pincode': '411001',
    'opening_time': '06:00',
    'closing_time': '22:00',
    'weekly_off': ['sunday'],
    'approval_status': 'approved',
    'public_listing_enabled': true,
    'women_friendly': true,
    'women_only': false,
    'facilities': [
      {'id': 1, 'name': 'Sauna'},
    ],
    'branches': [
      {
        'id': 20,
        'name': 'Downtown Branch',
        'address_line': '14 MG Road',
        'city': 'Pune',
        'is_active': true,
        'facilities': [
          {'id': 1, 'name': 'Sauna'},
        ],
      },
    ],
    ...?updatedProfilePayload,
  };

  @override
  Future<Map<String, dynamic>> updateGymProfile(
    Map<String, dynamic> payload,
  ) async {
    updatedProfilePayload = payload;
    return payload;
  }

  @override
  Future<Map<String, dynamic>> fetchGymPublicListingSettings() async => {
    'id': 10,
    'name': 'Atlas Iron',
    'slug': 'atlas-iron',
    'city': 'Pune',
    'contact_number': '',
    'public_listing_approval_status': 'pending',
    'public_listing_enabled': false,
    'show_pricing': false,
    'pricing_visible': false,
    'trial_available': false,
    'contact_visible': false,
  };

  @override
  Future<Map<String, dynamic>> updateGymPublicListingSettings(
    Map<String, dynamic> payload,
  ) async {
    updatedListingPayload = payload;
    return {
      'message':
          'Public listing settings saved. This gym remains private until it is active and approved.',
      'data': payload,
    };
  }

  @override
  Future<Map<String, dynamic>> fetchGymReport(
    String reportKey, {
    Map<String, dynamic>? queryParameters,
  }) async {
    lastReportKey = reportKey;
    lastReportQuery = queryParameters;
    return {
      'key': reportKey,
      'description': 'Daily operations summary.',
      'filters': {'start_date': '2026-12-01', 'end_date': '2026-12-07'},
      'summary_cards': [
        {'label': 'Collections', 'value': '₹42,000', 'hint': 'Last 7 days'},
        {'label': 'Check-ins', 'value': '184', 'hint': 'Across 1 branch'},
      ],
      'charts': {
        'attendance': [
          {'date': '2026-12-06', 'label': '06 Dec', 'value': 24},
          {'date': '2026-12-07', 'label': '07 Dec', 'value': 31},
        ],
        'revenue': [
          {'date': '2026-12-06', 'label': '06 Dec', 'value': 18000},
          {'date': '2026-12-07', 'label': '07 Dec', 'value': 24000},
        ],
      },
      'chart_cards': [
        {'label': 'Peak day', 'value': '07 Dec', 'hint': '31 check-ins'},
      ],
      'columns': ['Member', 'Plan', 'Amount'],
      'rows': [
        ['Aarav Sharma', 'Monthly Pro', '₹2,500'],
      ],
    };
  }

  @override
  Future<Map<String, dynamic>> fetchGymSettings() async => {
    'attendance_duplicate_checkin_rule': true,
    'transactional_email_enabled': true,
    'billing_settings_placeholder': 'Collect dues by the 5th of each month.',
    'staff_permission_defaults': ['view_billing', 'manage_attendance'],
    'recent_email_deliveries': [
      {
        'id': 1,
        'subject': 'Welcome to Atlas Iron',
        'recipient_email': 'aarav@gym.test',
        'status': 'sent',
        'created_at': '2026-12-07T08:00:00Z',
      },
    ],
  };

  @override
  Future<Map<String, dynamic>> updateGymSettings(
    Map<String, dynamic> payload,
  ) async {
    updatedSettingsPayload = payload;
    return payload;
  }
}

void main() {
  testWidgets(
    'GymProfileWorkspace renders checklist/tabs and validates Edit Gym Profile form on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _AdminPagesTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: GymProfileWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Atlas Iron'), findsOneWidget);
      expect(find.text('Edit gym profile'), findsOneWidget);
      expect(find.text('Add contact number'), findsOneWidget);

      await tester.tap(find.text('Edit gym profile'));
      await tester.pumpAndSettle();

      // Clear required City and provide unpaired Latitude to trigger validation errors.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'City *'),
        '',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Latitude'),
        '18.5204',
      );
      await tester.tap(find.text('Save gym profile'));
      await tester.pumpAndSettle();

      expect(find.text('City is required.'), findsOneWidget);
      expect(find.text('Required with latitude.'), findsOneWidget);
      expect(repo.updatedProfilePayload, isNull);

      // Provide valid City + paired Longitude + valid Phone.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'City *'),
        'Pune',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Longitude'),
        '73.8567',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Contact number'),
        '+91 98765 43210',
      );
      await tester.tap(find.text('Save gym profile'));
      await tester.pumpAndSettle();

      expect(repo.updatedProfilePayload?['city'], 'Pune');
      expect(repo.updatedProfilePayload?['latitude'], 18.5204);
      expect(repo.updatedProfilePayload?['longitude'], 73.8567);
      expect(repo.updatedProfilePayload, isNot(contains('timings')));

      await tester.tap(find.text('Branches').last);
      await tester.pumpAndSettle();
      expect(find.text('Downtown Branch'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Gym Profile edits and saves split and overnight hours', (
    tester,
  ) async {
    _setPhoneViewport(tester);
    final repo = _AdminPagesTestRepository()
      ..updatedProfilePayload = {
        'timings': {
          'monday': [
            {'open': '06:00', 'close': '10:00'},
            {'open': '16:00', 'close': '20:00'},
          ],
          'tuesday': {'open': '08:00', 'close': '18:00'},
        },
      };
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: GymProfileWorkspace(appUser: _ownerUser(), repository: repo),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Edit gym profile'));
    await tester.pumpAndSettle();

    Future<void> editDay(String label) async {
      final day = find.descendant(
        of: find.byType(BottomSheet).last,
        matching: find.text(label),
      );
      await tester.ensureVisible(day);
      await tester.pumpAndSettle();
      await tester.tap(day.hitTestable());
      await tester.pumpAndSettle();
    }

    await editDay('Monday');
    expect(find.text('Monday hours'), findsOneWidget);
    expect(find.text('16:00'), findsOneWidget);
    await tester.tap(find.text('Add time slot'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Opens').last,
      '22:00',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Closes').last,
      '22:00',
    );
    await tester.tap(find.text('Apply hours'));
    await tester.pumpAndSettle();
    expect(find.text('Use a different time'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Closes').last,
      '01:00',
    );
    await tester.tap(find.text('Copy to other days'));
    await tester.pumpAndSettle();
    final copyDay = find.descendant(
      of: find.byType(BottomSheet).last,
      matching: find.widgetWithText(FilterChip, 'Wednesday'),
    );
    await tester.ensureVisible(copyDay);
    await tester.tap(copyDay.hitTestable());
    await tester.tap(find.text('Apply hours'));
    await tester.pumpAndSettle();

    await editDay('Tuesday');
    await tester.tap(find.byTooltip('Remove time slot 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply hours'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save gym profile'));
    await tester.pumpAndSettle();

    final payload = repo.updatedProfilePayload!;
    final timings = payload['timings'] as Map;
    expect(timings['monday'], [
      {'open': '06:00', 'close': '10:00'},
      {'open': '16:00', 'close': '20:00'},
      {'open': '22:00', 'close': '01:00'},
    ]);
    expect(timings['wednesday'], timings['monday']);
    expect(timings['tuesday'], isEmpty);
    expect(timings.keys, hasLength(7));
    expect(payload['weekly_off'], containsAll(['tuesday', 'sunday']));
    expect(payload['timezone'], 'Asia/Kolkata');
    expect(find.text('22:00–01:00 next day'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'PublicListingWorkspace shows readiness warning and saves visibility toggles on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _AdminPagesTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: PublicListingWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Live discovery preview'), findsOneWidget);
      expect(find.text('Visibility controls'), findsOneWidget);

      final verticalScroll = find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ).first;
      await tester.scrollUntilVisible(
        find.text('Contact visible'),
        200,
        scrollable: verticalScroll,
      );
      await tester.ensureVisible(find.text('Contact visible'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Contact visible'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.textContaining('no contact number is set in Gym Profile yet'),
        150,
        scrollable: verticalScroll,
      );
      expect(
        find.textContaining('no contact number is set in Gym Profile yet'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('Public listing enabled'),
        -200,
        scrollable: verticalScroll,
      );
      await tester.ensureVisible(find.text('Public listing enabled'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Public listing enabled'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Save listing settings').hitTestable(),
        200,
        scrollable: verticalScroll,
      );
      await tester.tap(find.text('Save listing settings'));
      await tester.pumpAndSettle();

      expect(repo.updatedListingPayload?['public_listing_enabled'], isTrue);
      expect(repo.updatedListingPayload?['contact_visible'], isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'GymReportsWorkspace preserves trend card contract and validates date range filter on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _AdminPagesTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: GymReportsWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final verticalScroll = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      expect(find.text('Gym Reports'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('admin-reports-trend-card')),
        250,
        scrollable: verticalScroll,
      );
      expect(find.byKey(const ValueKey('admin-reports-trend-card')), findsOneWidget);
      expect(find.text('Attendance Trend'), findsOneWidget);

      await tester.ensureVisible(
        find.descendant(
          of: find.byKey(const ValueKey('admin-reports-trend-card')),
          matching: find.text('Collections'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('admin-reports-trend-card')),
          matching: find.text('Collections'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Revenue Trend'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Period Highlights'),
        250,
        scrollable: verticalScroll,
      );
      expect(find.text('Period Highlights'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Aarav Sharma'),
        250,
        scrollable: verticalScroll,
      );
      expect(find.text('Aarav Sharma'), findsOneWidget);

      await tester.ensureVisible(find.text('Aarav Sharma'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aarav Sharma'));
      await tester.pumpAndSettle();
      expect(find.text('Row details'), findsOneWidget);
      await tester.tap(find.byTooltip('Close row details'));
      await tester.pumpAndSettle();

      await tester.drag(verticalScroll, const Offset(0, 1200));
      await tester.pumpAndSettle();
      await tester.tap(find.text('7D'));
      await tester.pumpAndSettle();
      expect(repo.lastReportQuery?['start_date'], isNotNull);
      expect(repo.lastReportQuery?['end_date'], isNotNull);

      await tester.tap(find.text('Revenue').first);
      await tester.pumpAndSettle();
      expect(repo.lastReportKey, 'revenue');

      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Filter report'), findsOneWidget);
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'GymSettingsWorkspace validates billing note length and saves policies & permissions on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _AdminPagesTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: GymSettingsWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('auto-marked out after 2 hours max', findRichText: false).evaluate().isEmpty ? find.textContaining('2 hours max') : find.textContaining('2 hours max'), findsOneWidget);
      expect(find.text('Welcome to Atlas Iron'), findsOneWidget);

      final outerScroll = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      // Exceed 5000 char limit on billing notes -> inline error prevents save.
      await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'Billing notes'),
        250,
        scrollable: outerScroll,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Billing notes'),
        'a' * 5001,
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Save settings'),
        -300,
        scrollable: outerScroll,
      );
      await tester.ensureVisible(find.text('Save settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Billing notes must be 5000 characters or fewer.'),
        250,
        scrollable: outerScroll,
      );
      expect(
        find.text('Billing notes must be 5000 characters or fewer.'),
        findsOneWidget,
      );
      expect(repo.updatedSettingsPayload, isNull);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Billing notes'),
        'Updated invoice footer note.',
      );
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Permissions'),
        -300,
        scrollable: outerScroll,
      );
      await tester.ensureVisible(find.text('Permissions'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Permissions'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('View reports'),
        250,
        scrollable: outerScroll,
      );
      await tester.ensureVisible(find.text('View reports'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View reports'));
      await tester.pumpAndSettle();

      expect(find.text('Account'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Save settings'),
        -300,
        scrollable: outerScroll,
      );
      await tester.ensureVisible(find.text('Save settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save settings'));
      await tester.pumpAndSettle();

      expect(
        repo.updatedSettingsPayload?['billing_settings_placeholder'],
        'Updated invoice footer note.',
      );
      expect(
        repo.updatedSettingsPayload?['staff_permission_defaults'],
        contains('view_reports'),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
