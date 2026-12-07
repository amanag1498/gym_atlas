import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/membership_plans_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

class _CatalogRepository extends AdminRepository {
  _CatalogRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async {
    final items = switch (path) {
      '/gym/membership-plans' => [
        {
          'id': 1,
          'name': 'Strength Unlimited',
          'branch_id': 2,
          'status': 'active',
          'billing_type': 'paid',
          'billing_period': 'month',
          'plan_price': '2499',
          'joining_fee': '499',
          'duration_days': 30,
          'pt_included': true,
          'member_memberships_count': 37,
          'active_subscriptions_count': 12,
          'description': 'Unlimited gym access and one coaching session.',
        },
        {
          'id': 2,
          'name': 'Starter Pass',
          'status': 'inactive',
          'billing_type': 'free',
          'billing_period': 'week',
          'duration_days': 7,
        },
      ],
      '/gym/branches' => [
        {'id': 2, 'name': 'Downtown'},
      ],
      _ => throw ArgumentError.value(path),
    };
    return PaginatedResponse(
      items: items,
      currentPage: 1,
      lastPage: 1,
      total: items.length,
    );
  }

  @override
  Future<Map<String, dynamic>> fetchGymProfile() async => {'id': 10};
}

Future<void> _pumpCatalog(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(375, 850));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.build(),
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GymMembershipPlansWorkspace(
              appUser: AppUser.fromJson({
                'active_role': 'gym_owner',
                'roles': ['gym_owner'],
                'permissions': ['membership_plan.manage'],
              }),
              repository: _CatalogRepository(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows reported enrollments in the catalog and plan details', (
    tester,
  ) async {
    await _pumpCatalog(tester);

    expect(find.text('Rs 2,499'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Downtown'), findsOneWidget);
    expect(find.text('37'), findsOneWidget);
    expect(find.text('12'), findsNothing);

    await tester.tap(find.text('Strength Unlimited'));
    await tester.pumpAndSettle();
    expect(find.text('Plan details'), findsOneWidget);
    expect(find.text('37'), findsNWidgets(2));

    await tester.tap(find.text('Edit plan'));
    await tester.pumpAndSettle();
    expect(find.text('Save changes'), findsOneWidget);
    expect(find.text('Strength Unlimited').hitTestable(), findsOneWidget);
  });

  testWidgets('filters by status, search, and billing and resets the catalog', (
    tester,
  ) async {
    await _pumpCatalog(tester);

    await tester.tap(find.text('Inactive').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('1 plan'), findsOneWidget);
    expect(find.text('Starter Pass'), findsOneWidget);
    expect(find.text('Free tier'), findsOneWidget);
    expect(find.text('Strength Unlimited'), findsNothing);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Downtown');
    await tester.pumpAndSettle();
    expect(find.text('1 plan'), findsOneWidget);
    expect(find.text('Strength Unlimited'), findsOneWidget);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter plans'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Free tier').hitTestable());
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.text('Starter Pass'), findsOneWidget);
    expect(find.text('Strength Unlimited'), findsNothing);

    await tester.tap(find.text('Create plan'));
    await tester.pumpAndSettle();
    expect(find.text('Plan name'), findsOneWidget);
    expect(find.text('Create plan').hitTestable(), findsNWidgets(2));
  });
}
