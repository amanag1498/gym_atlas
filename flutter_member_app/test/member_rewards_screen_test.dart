import 'package:flutter/material.dart';
import 'package:flutter_member_app/core/theme/app_theme.dart';
import 'package:flutter_member_app/src/core/api_client.dart';
import 'package:flutter_member_app/src/features/member/member_repository.dart';
import 'package:flutter_member_app/src/features/member/member_rewards_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('rewards keeps goals, rankings, and history accessible', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final repository = _RewardsRepository();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: MemberRewardsScreen(repository: repository),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1,248'), findsOneWidget);
    expect(find.text('8,320 steps'), findsOneWidget);
    expect(find.text('Recent points'), findsNothing);

    await tester.tap(find.text('Rankings'));
    await tester.pumpAndSettle();
    expect(find.text('Global top 10'), findsOneWidget);
    expect(find.text('Gym top 10'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(SwitchListTile),
      230,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey<String>('rankings')),
        matching: find.byType(Scrollable),
      ),
    );
    final toggle = find.byType(Switch);
    await Scrollable.ensureVisible(
      tester.element(toggle),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(repository.visible, isTrue);

    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Owner achievement'), findsOneWidget);
    expect(find.text('+20 global'), findsOneWidget);
    expect(find.text('+20 gym'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _RewardsRepository extends MemberRepository {
  _RewardsRepository() : super(MemberApiClient());

  bool visible = false;

  @override
  Future<Map<String, dynamic>> fetchRewards() async => {
    'data': {
      'enabled': true,
      'leaderboard_visible': visible,
      'global': {
        'points': 1248,
        'private_rank': 18,
        'top_ten': [
          {'rank': 1, 'display_name': 'Maya R.', 'points': 2350},
        ],
      },
      'gym': {
        'gym_name': 'Atlas Strength and Performance Club',
        'points': 285,
        'private_rank': 4,
        'top_ten': [
          {'rank': 1, 'display_name': 'Jordan', 'points': 530},
        ],
        'streak': {'current_days': 4, 'best_days': 6},
      },
      'today_steps': {
        'steps': 8320,
        'points': 7,
        'next_target': 9000,
        'next_target_points': 10,
      },
      'global_streak': {'current_days': 4, 'best_days': 9},
      'weekly_quest': {'visits': 2, 'target': 3},
      'referral': {'code': 'ABC123', 'can_apply': true},
      'badges': [
        {'slug': 'first_visit'},
      ],
      'recent_events': [
        {
          'description': 'Owner achievement',
          'global_points': 20,
          'gym_points': 20,
        },
      ],
    },
  };

  @override
  Future<Map<String, dynamic>> updateRewardProfile({
    required bool leaderboardVisible,
    String? displayName,
  }) async {
    visible = leaderboardVisible;
    return {};
  }
}
