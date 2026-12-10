import 'package:flutter/material.dart';
import 'package:flutter_member_app/core/theme/app_theme.dart';
import 'package:flutter_member_app/core/widgets/premium_card.dart';
import 'package:flutter_member_app/src/core/api_client.dart';
import 'package:flutter_member_app/src/features/member/member_membership_screen.dart';
import 'package:flutter_member_app/src/features/member/member_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_flutter_core/guides.dart';

void main() {
  testWidgets(
    'membership keeps identity and metrics in one card at large text',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: MemberMembershipScreen(
              repository: _MembershipRepository(),
              onDiscoverGyms: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final summary = find.descendant(
        of: find.byWidgetPredicate(
          (widget) =>
              widget is GuideTarget &&
              widget.id == 'member_membership_v1/status',
        ),
        matching: find.byType(PremiumCard),
      );
      expect(summary, findsOneWidget);
      for (final text in [
        'Atlas Performance Club',
        'Main Branch',
        'Active',
        '₹1000',
        '03 Jan 2027',
        'Status',
        'Paid',
        'Expiry',
      ]) {
        expect(
          find.descendant(of: summary, matching: find.text(text)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: summary, matching: find.byType(VerticalDivider)),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _MembershipRepository extends MemberRepository {
  _MembershipRepository() : super(MemberApiClient());

  @override
  Future<Map<String, dynamic>> fetchMembership() async => {
    'data': {
      'status': 'active',
      'current_gym': {'name': 'Atlas Performance Club'},
      'branch': {'name': 'Main Branch'},
      'amount_paid': 1000,
      'expiry_date': '2027-01-03',
    },
  };
}
