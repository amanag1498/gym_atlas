import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/scheduled_reminders_workspace.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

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
  permissions: ['notification.manage'],
  isActive: true,
  gyms: [
    {
      'id': 10,
      'name': 'Atlas Iron',
      'branches': [
        {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch'},
      ],
    },
  ],
  branches: [
    {'id': 20, 'gym_id': 10, 'name': 'Downtown Branch'},
  ],
);

class _RemindersTestRepository extends AdminRepository {
  _RemindersTestRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  @override
  int? get activeGymId => 10;

  @override
  int? get activeBranchId => 20;

  final List<({String? status, String? type, String? search})> fetchCalls = [];
  Map<String, dynamic>? lastRunEnginePayload;
  int _pendingCount = 2;
  int _sentCount = 1;

  final List<Map<String, dynamic>> _items = [
    {
      'id': 801,
      'user_id': 101,
      'gym_id': 10,
      'branch_id': 20,
      'member_membership_id': 51,
      'type': 'membership_expiry',
      'title': 'Membership expiring in 3 days',
      'body': 'Renew your Monthly Pro plan before 10 Dec to keep access active.',
      'status': 'pending',
      'scheduled_for': '2026-12-07T08:00:00Z',
      'sent_at': null,
      'payload': {'days_remaining': 3, 'balance_due': '₹0'},
      'user': {
        'id': 101,
        'name': 'Aarav Sharma',
        'email': 'aarav@gym.test',
      },
      'branch': {'id': 20, 'name': 'Downtown Branch'},
      'membership': {
        'id': 51,
        'membership_plan_id': 41,
        'membership_plan': {'id': 41, 'name': 'Monthly Pro'},
      },
    },
    {
      'id': 802,
      'user_id': 102,
      'gym_id': 10,
      'branch_id': 20,
      'member_membership_id': 52,
      'type': 'payment_due',
      'title': 'Installment balance due',
      'body': '₹1,200 installment is due this week at Downtown Branch.',
      'status': 'sent',
      'scheduled_for': '2026-12-06T09:00:00Z',
      'sent_at': '2026-12-06T09:05:00Z',
      'payload': {'amount_due': '₹1,200'},
      'user': {
        'id': 102,
        'name': 'Meera Nair',
        'email': 'meera@gym.test',
      },
      'branch': {'id': 20, 'name': 'Downtown Branch'},
      'membership': {
        'id': 52,
        'membership_plan_id': 42,
        'membership_plan': {'id': 42, 'name': 'Quarterly Strength'},
      },
    },
  ];

  @override
  Future<ScheduledRemindersPage> fetchScheduledReminders({
    int page = 1,
    int perPage = 20,
    String? status,
    String? type,
    String? search,
  }) async {
    fetchCalls.add((status: status, type: type, search: search));
    final filtered = _items.where((item) {
      if (status != null && item['status'] != status) return false;
      if (type != null && item['type'] != type) return false;
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        final haystack =
            '${item['title']} ${item['body']} ${(item['user'] as Map)['name']}'
                .toLowerCase();
        if (!haystack.contains(q)) return false;
      }
      return true;
    }).toList();

    return ScheduledRemindersPage(
      items: filtered,
      currentPage: page,
      lastPage: 1,
      total: filtered.length,
      pendingCount: _pendingCount,
      sentCount: _sentCount,
      types: const {
        'membership_expiry': 'Membership Expiry',
        'payment_due': 'Payment Due',
        'custom_due': 'Custom Due',
        'attendance_inactivity': 'Attendance Inactivity',
        'workout_reminder': 'Workout Reminder',
        'missed_workout_follow_up': 'Missed Workout Follow Up',
        'workout_streak': 'Workout Streak',
      },
    );
  }

  @override
  Future<int> runReminderEngine(Map<String, dynamic> payload) async {
    lastRunEnginePayload = payload;
    _pendingCount = 0;
    _sentCount = 3;
    return 2;
  }
}

void main() {
  testWidgets(
    'ScheduledRemindersWorkspace renders summary, status tabs, filters, Attendance-style cards, details, and run engine on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _RemindersTestRepository();
      Map<String, dynamic>? openedMember;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: ScheduledRemindersWorkspace(
              appUser: _ownerUser(),
              repository: repo,
              onOpenMemberDetail: (member) async {
                openedMember = member;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pending'), findsWidgets);
      expect(find.text('Sent'), findsWidgets);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('Membership expiring in 3 days'), findsOneWidget);
      expect(find.text('Installment balance due'), findsOneWidget);
      expect(find.text('Plan: Monthly Pro'), findsOneWidget);

      // Status pill tabs trigger API queries with matching status.
      await tester.tap(
        find.descendant(
          of: find.byType(AtlasPillTabBar),
          matching: find.text('Pending'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.fetchCalls.last.status, 'pending');
      expect(find.text('Membership expiring in 3 days'), findsOneWidget);
      expect(find.text('Installment balance due'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(AtlasPillTabBar),
          matching: find.text('Sent'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.fetchCalls.last.status, 'sent');
      expect(find.text('Installment balance due'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AtlasPillTabBar),
          matching: find.text('All'),
        ),
      );
      await tester.pumpAndSettle();
      expect(repo.fetchCalls.last.status, isNull);

      // Open filter sheet and pick Payment Due type.
      await tester.tap(find.byIcon(Icons.tune_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Filter reminders'), findsOneWidget);
      await tester.tap(find.text('Payment Due').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(repo.fetchCalls.last.type, 'payment_due');
      expect(find.text('Type: Payment Due'), findsOneWidget);

      // Clear active type filter chip.
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();
      expect(repo.fetchCalls.last.type, isNull);

      // Open details sheet and verify metadata + member profile trigger.
      await tester.tap(find.text('View details').first);
      await tester.pumpAndSettle();
      expect(find.text('Schedule & status'), findsOneWidget);
      expect(find.text('Days Remaining'), findsOneWidget);
      expect(find.text('Monthly Pro'), findsWidgets);
      await tester.tap(find.text('Open member profile'));
      await tester.pumpAndSettle();
      expect(openedMember?['id'], 101);

      // Open Run due reminders bottom sheet, choose Payment Due, and execute.
      await tester.tap(find.text('Run due reminders'));
      await tester.pumpAndSettle();
      expect(find.text('Reminder scope'), findsOneWidget);
      await tester.tap(find.text('Payment Due').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run reminders now'));
      await tester.pumpAndSettle();

      expect(repo.lastRunEnginePayload?['type'], 'payment_due');
      expect(repo.lastRunEnginePayload?['gym_id'], 10);
      expect(repo.lastRunEnginePayload?['branch_id'], 20);
      expect(find.text('Processed 2 due reminders.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
