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
    expect(find.text('Global standings'), findsOneWidget);
    expect(find.text('Maya R.'), findsOneWidget);
    expect(find.text('Your standing'), findsOneWidget);
    expect(find.text('Private'), findsOneWidget);
    await tester.tap(find.byTooltip('Choose leaderboard'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gym'));
    await tester.pumpAndSettle();
    expect(find.text('Gym standings'), findsOneWidget);
    expect(find.text('Jordan'), findsOneWidget);
    expect(find.text('Maya R.'), findsNothing);
    await tester.tap(find.byTooltip('Leaderboard settings'));
    await tester.pumpAndSettle();
    final toggle = find.byType(Switch);
    await Scrollable.ensureVisible(tester.element(toggle), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(repository.visible, isTrue);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Activity'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Tuesday, 8 Dec 2026'), findsOneWidget);
    expect(find.text('Owner achievement'), findsOneWidget);
    expect(find.text('+20 global'), findsOneWidget);
    expect(find.text('+20 gym'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rewards supports perk claim confirmation, exhausted state, referral validation, how-it-works sheet, self highlight, and pagination',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repository = _RichRewardsRepository();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: MemberRewardsScreen(repository: repository),
        ),
      );
      await tester.pumpAndSettle();

      // Open "How rewards work" sheet
      await tester.tap(find.byTooltip('How rewards work'));
      await tester.pumpAndSettle();
      expect(find.text('How rewards work'), findsOneWidget);
      expect(find.text('Gym check-ins & streaks'), findsOneWidget);
      await tester.tap(find.byTooltip('Close rewards guide'));
      await tester.pumpAndSettle();

      // Custom Global & Gym goals under Your goals
      expect(find.text('Monthly 12 Visits'), findsOneWidget);
      expect(find.text('7 of 12 visits'), findsOneWidget);
      expect(
        find.text('Show up three times every week · This month · +40 gym pts'),
        findsOneWidget,
      );
      expect(find.text('Weekly 20k Steps'), findsOneWidget);
      expect(find.text('22,000 of 20,000 steps'), findsOneWidget);
      expect(find.text('This week · +25 global pts'), findsOneWidget);
      expect(find.text('Gym'), findsWidgets);
      expect(find.text('Global'), findsWidgets);
      expect(find.text('Done'), findsNWidgets(2));

      // Perk section: one claimable, one exhausted
      await tester.scrollUntilVisible(
        find.text('Protein Shake'),
        220,
        scrollable: find.descendant(
          of: find.byKey(const PageStorageKey<String>('overview')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Ready to claim'), findsOneWidget);
      expect(find.text('3 left'), findsOneWidget);
      expect(find.text('Limited Mug'), findsOneWidget);
      expect(find.text('Limit reached'), findsOneWidget);
      expect(find.text('Claim perk'), findsOneWidget); // Only 1 active button

      // Confirm claim dialog
      await tester.ensureVisible(find.text('Claim perk'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Claim perk'));
      await tester.pumpAndSettle();
      expect(find.text('Claim gym perk?'), findsOneWidget);
      await tester.tap(find.text('Confirm claim'));
      await tester.pumpAndSettle();
      expect(repository.claimedPerkId, 11);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('1 of 2 earned'),
        180,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('First Visit'), findsOneWidget);
      expect(find.text('Centurion'), findsOneWidget);
      expect(find.text('100 global points'), findsOneWidget);
      expect(find.text('Locked'), findsOneWidget);

      // Referral dialog validation & honest backend feedback
      await tester.scrollUntilVisible(
        find.text('Have a friend’s code?'),
        220,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('overview')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Have a friend’s code?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Have a friend’s code?'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'SHORT');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('Enter an 8-character referral code'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'FRIEND99');
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(repository.appliedCode, 'FRIEND99');
      expect(
        find.textContaining('Code applied for gym referrals.'),
        findsOneWidget,
      );

      // Rankings highlights current user
      await tester.tap(find.text('Rankings'));
      await tester.pumpAndSettle();
      expect(find.text('You'), findsOneWidget);
      expect(find.text('#2'), findsOneWidget);
      expect(find.text('Sam Rivera'), findsOneWidget);
      expect(find.text('#1'), findsOneWidget);
      expect(find.text('Your standing'), findsNothing);

      // Activity pagination
      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Load more activity'), findsOneWidget);
      await tester.tap(find.text('Load more activity'));
      await tester.pumpAndSettle();
      expect(find.text('Older workout bonus'), findsOneWidget);
      expect(find.text('Load more activity'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('home rewards card combines points, goals, and claimable perks', (
    tester,
  ) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.build(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: MemberRewardsHomeCard(
              rewards: {
                'enabled': true,
                'global': {'points': 540, 'private_rank': 2},
                'gym': {
                  'gym_name': 'Atlas Club',
                  'points': 160,
                  'private_rank': 3,
                  'streak': {'current_days': 5, 'best_days': 7},
                },
                'global_streak': {'current_days': 5, 'best_days': 9},
                'today_steps': {
                  'steps': 6500,
                  'points': 7,
                  'next_target': 9000,
                  'next_target_points': 10,
                },
                'weekly_quest': {'visits': 2, 'target': 3},
                'goals': [
                  {
                    'title': 'Build consistency',
                    'current_value': 2,
                    'target_value': 4,
                  },
                ],
                'perks': [
                  {
                    'id': 1,
                    'title': 'Free Locker Month',
                    'unlocked': true,
                    'can_claim': true,
                    'claim_status': null,
                  },
                ],
              },
              onTap: () => tapped = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('1 gym perk ready to claim'), findsOneWidget);
    expect(find.text('540'), findsOneWidget);
    expect(find.text('Lifetime points'), findsOneWidget);
    expect(find.text('160'), findsOneWidget);
    expect(find.text('Gym points · 30 days'), findsOneWidget);
    expect(find.text('Your goals'), findsOneWidget);
    expect(find.text('6,500 / 9,000 steps · 10 pts at target'), findsOneWidget);
    expect(find.text('Weekly gym goal'), findsOneWidget);
    expect(find.text('2 / 3 visits'), findsOneWidget);
    expect(find.text('Build consistency'), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNWidgets(3));
    await tester.tap(find.text('Weekly gym goal'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}

class _RichRewardsRepository extends MemberRepository {
  _RichRewardsRepository() : super(MemberApiClient());

  int? claimedPerkId;
  String? appliedCode;

  @override
  Future<Map<String, dynamic>> fetchRewards() async => {
    'data': {
      'enabled': true,
      'leaderboard_visible': true,
      'display_name': 'Maya M',
      'gym_status': 'active',
      'global': {
        'points': 420,
        'private_rank': 1,
        'participant_count': 40,
        'top_ten': [
          {
            'rank': 1,
            'display_name': 'Maya M',
            'points': 420,
            'is_current_user': true,
          },
          {'rank': 2, 'display_name': 'Sam Rivera', 'points': 395},
        ],
      },
      'gym': {
        'gym_name': 'Atlas Club',
        'points': 120,
        'private_rank': 2,
        'participant_count': 12,
        'top_ten': [
          {
            'rank': 1,
            'display_name': 'Jordan',
            'points': 180,
            'is_current_user': false,
          },
        ],
        'streak': {'current_days': 3, 'best_days': 6},
      },
      'today_steps': {
        'steps': 3200,
        'points': 3,
        'next_target': 6000,
        'next_target_points': 7,
      },
      'global_streak': {'current_days': 3, 'best_days': 6},
      'weekly_quest': {'visits': 3, 'target': 3},
      'goals': [
        {
          'id': 101,
          'scope': 'gym',
          'title': 'Monthly 12 Visits',
          'description': 'Show up three times every week',
          'metric_type': 'gym_visits',
          'cadence': 'monthly',
          'current_value': 7,
          'target_value': 12,
          'global_points': 0,
          'gym_points': 40,
          'completed': false,
          'period_label': 'This month',
        },
        {
          'id': 102,
          'scope': 'global',
          'title': 'Weekly 20k Steps',
          'metric_type': 'total_steps',
          'cadence': 'weekly',
          'current_value': 22000,
          'target_value': 20000,
          'global_points': 25,
          'gym_points': 0,
          'completed': true,
          'period_label': 'This week',
        },
      ],
      'perks': [
        {
          'id': 11,
          'title': 'Protein Shake',
          'description': 'Complimentary whey shake at reception.',
          'current_points': 120,
          'required_points': 100,
          'unlocked': true,
          'remaining_claims': 3,
          'is_exhausted': false,
          'can_claim': true,
          'claim_status': null,
        },
        {
          'id': 12,
          'title': 'Limited Mug',
          'description': 'Out of stock.',
          'current_points': 120,
          'required_points': 50,
          'unlocked': true,
          'remaining_claims': 0,
          'is_exhausted': true,
          'can_claim': false,
          'claim_status': null,
        },
      ],
      'badges_catalog': [
        {
          'slug': 'first_visit',
          'title': 'First Visit',
          'description': 'First visit',
          'earned': true,
        },
        {
          'slug': 'centurion',
          'title': 'Centurion',
          'description': '100 global points',
          'earned': false,
        },
      ],
      'referral': {
        'code': 'MAYA1234',
        'can_apply': appliedCode == null,
        'applied': appliedCode != null,
        'email_verified': true,
        'invited_count': 2,
        'converted_count': 1,
      },
      'events_has_more': true,
      'recent_events': [
        {
          'type': 'attendance',
          'description': 'Gym visit bonus',
          'earned_at': '2026-12-08T07:30:00+05:30',
          'global_points': 10,
          'gym_points': 10,
        },
      ],
    },
  };

  @override
  Future<Map<String, dynamic>> claimRewardPerk(int perkId) async {
    claimedPerkId = perkId;
    return {
      'data': {'claimed': true},
    };
  }

  @override
  Future<Map<String, dynamic>> applyReferralCode(String code) async {
    appliedCode = code;
    return {
      'message':
          'Code applied for gym referrals. App signup bonus is only for new members before their first activity.',
      'data': {'accepted': true, 'app_eligible': false},
    };
  }

  @override
  Future<Map<String, dynamic>> fetchRewardEvents({
    int page = 1,
    int perPage = 20,
  }) async => {
    'data': {
      'current_page': page,
      'last_page': 2,
      'has_more': false,
      'items': [
        {
          'type': 'workout_global',
          'description': 'Older workout bonus',
          'global_points': 5,
          'gym_points': 0,
        },
      ],
    },
  };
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
          'earned_at': '2026-12-07T21:00:00Z',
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
