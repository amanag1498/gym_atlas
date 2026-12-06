import 'package:flutter/material.dart';
import 'package:flutter_admin_app/features/admin/compensation_workspace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const recipients = [
    {'id': 11, 'name': 'Rahul Trainer', 'worker_type': 'trainer'},
    {'id': 12, 'name': 'Priya Sales', 'worker_type': 'staff'},
  ];

  Future<void> pumpEditor(
    WidgetTester tester, {
    required List<Map<String, dynamic>> allocations,
    required ValueChanged<List<Map<String, dynamic>>> onChanged,
    double extra = 2000,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CommissionAllocationsEditor(
              recipients: recipients,
              commissionableExtra: extra,
              allocations: allocations,
              onChanged: onChanged,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows empty state and adds a split row', (tester) async {
    List<Map<String, dynamic>>? latest;
    await pumpEditor(
      tester,
      allocations: const [],
      onChanged: (value) => latest = value,
    );

    expect(find.textContaining('No commission splits added'), findsOneWidget);

    await tester.tap(find.text('Add split'));
    await tester.pumpAndSettle();

    expect(latest, isNotNull);
    expect(latest, hasLength(1));
    expect(latest!.first['recipient_user_id'], isNotNull);
    expect(latest!.first['category'], isNotNull);
    expect(latest!.first['calculation_type'], isNotNull);
    expect(latest!.first['recurrence'], isNotNull);
  });

  testWidgets('flags allocations that exceed the commissionable extra', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      extra: 1000,
      allocations: const [
        {
          'recipient_user_id': 11,
          'recipient_type': 'trainer',
          'category': 'pt',
          'calculation_type': 'fixed',
          'value': 1500,
          'recurrence': 'recurring',
        },
      ],
      onChanged: (_) {},
    );

    expect(find.textContaining('Over-allocated'), findsOneWidget);
  });

  testWidgets('shows remaining pool for a valid percentage split', (
    tester,
  ) async {
    await pumpEditor(
      tester,
      extra: 2000,
      allocations: const [
        {
          'recipient_user_id': 12,
          'recipient_type': 'staff',
          'category': 'sales',
          'calculation_type': 'percentage',
          'value': 25,
          'recurrence': 'one_time',
        },
      ],
      onChanged: (_) {},
    );

    expect(find.textContaining('Remaining pool'), findsOneWidget);
    expect(find.textContaining('Over-allocated'), findsNothing);
  });
}
