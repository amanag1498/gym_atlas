import 'package:flutter/material.dart';
import 'package:flutter_member_app/src/core/api_client.dart';
import 'package:flutter_member_app/src/core/models.dart';
import 'package:flutter_member_app/src/core/secure_storage_service.dart';
import 'package:flutter_member_app/src/features/auth/auth_service.dart';
import 'package:flutter_member_app/src/features/auth/session_controller.dart';
import 'package:flutter_member_app/src/features/member/member_gym_details_sheet.dart';
import 'package:flutter_member_app/src/features/member/member_home_screen.dart';
import 'package:flutter_member_app/src/features/member/member_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _FakeMemberRepository extends MemberRepository {
  _FakeMemberRepository(super.client, {required this.payloadBuilder});

  final Future<Map<String, dynamic>> Function() payloadBuilder;
  int fetchCalls = 0;

  @override
  Future<Map<String, dynamic>> fetchMyGym() async {
    fetchCalls += 1;
    return payloadBuilder();
  }
}

Map<String, dynamic> _sampleGymDetailsPayload({
  String state = 'open',
  String label = 'Open now',
  String detail = 'Closes at 10:00 PM',
  String? todayHours = '6:00 AM – 11:00 AM • 4:00 PM – 10:00 PM',
  int count = 12,
  String busynessLevel = 'moderate',
  String busynessLabel = 'Moderate',
  List<Map<String, dynamic>>? upcomingClosures,
}) {
  return {
    'gym': {
      'id': 11,
      'name': 'Atlas Performance Club',
      'description': 'Strength, Olympic lifting, and conditioning space.',
      'contact_number': '+91 98765 43210',
      'instagram_profile': 'atlasperformance',
      'is_verified': true,
      'facilities': [
        {'id': 1, 'name': 'Squat Racks'},
        {'id': 2, 'name': 'Locker Rooms'},
      ],
    },
    'active_branch': {
      'id': 21,
      'name': 'Downtown Studio',
      'address_line': '100 MG Road',
      'city': 'Bengaluru',
      'state': 'Karnataka',
      'pincode': '560001',
    },
    'operating_status': {
      'is_open_now': state == 'open' || state == 'closing_soon',
      'state': state,
      'label': label,
      'detail': detail,
      'today_hours_label': todayHours,
    },
    'live_occupancy': {
      'members_in_gym_count': count,
      'busyness_level': busynessLevel,
      'busyness_label': busynessLabel,
    },
    'weekly_schedule': [
      {
        'day': 'mon',
        'label': 'Monday',
        'formatted': '6:00 AM – 11:00 AM • 4:00 PM – 10:00 PM',
        'is_today': true,
        'is_weekly_off': false,
      },
      {
        'day': 'sun',
        'label': 'Sunday',
        'formatted': 'Weekly off',
        'is_today': false,
        'is_weekly_off': true,
      },
    ],
    'upcoming_closures':
        upcomingClosures ??
        const [
          {
            'id': 5,
            'closed_on': '2026-12-09',
            'reason': 'Diwali',
            'scope': 'gym',
            'days_away': 1,
            'is_today': false,
          },
        ],
    'trainers': const [
      {'id': 3, 'name': 'Coach Vikram', 'primary_specialization': 'Strength'},
    ],
    'branches': [
      {
        'id': 21,
        'name': 'Downtown Studio',
        'is_selected': true,
        'operating_status': {'state': state, 'label': label, 'detail': detail},
        'live_occupancy': {
          'members_in_gym_count': count,
          'busyness_level': busynessLevel,
          'busyness_label': busynessLabel,
        },
      },
      {
        'id': 22,
        'name': 'Indiranagar Club',
        'is_selected': false,
        'operating_status': {
          'state': 'open',
          'label': 'Open now',
          'detail': 'Closes at 11:00 PM',
        },
        'live_occupancy': {
          'members_in_gym_count': 4,
          'busyness_level': 'quiet',
          'busyness_label': 'Quiet',
        },
      },
    ],
  };
}

void main() {
  testWidgets(
    'home top gym card renders live status, count + busyness, hours, holiday banner and opens details bottom sheet',
    (tester) async {
      final client = MemberApiClient();
      final session =
          MemberSessionController(
              storage: const SecureStorageService(),
              apiClient: client,
              authService: AuthService(client),
            )
            ..user = const MemberUser(
              id: 1,
              name: 'Atlas Member',
              email: 'member@example.com',
              activeRole: 'member',
              isActive: true,
              roles: ['member'],
            )
            ..token = 'preview-token';

      final previewGymDetails = _sampleGymDetailsPayload();

      Widget buildHome({required Size size, required double textScale}) {
        return ChangeNotifierProvider<MemberSessionController>.value(
          value: session,
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(textScale),
                disableAnimations: true,
              ),
              child: MemberHomeScreen(
                storePreviewData: {
                  'context': {
                    'user_state': 'gym_member',
                    'member_profile': {'member_onboarding_completed': true},
                    'user': {'member_onboarding_completed': true},
                    'capabilities': <String, dynamic>{},
                    'selected_gym_id': 11,
                    'gym_relationships': [
                      {
                        'gym_id': 11,
                        'gym': {'name': 'Atlas Performance Club'},
                        'branch': {
                          'name': 'Downtown Studio',
                          'city': 'Bengaluru',
                        },
                        'operating_status':
                            previewGymDetails['operating_status'],
                        'live_occupancy': previewGymDetails['live_occupancy'],
                        'upcoming_closure':
                            (previewGymDetails['upcoming_closures'] as List)
                                .first,
                        'membership': <String, dynamic>{},
                      },
                    ],
                  },
                  'gym_details': previewGymDetails,
                },
              ),
            ),
          ),
        );
      }

      // 1. Standard compact screen
      await tester.pumpWidget(
        buildHome(size: const Size(360, 800), textScale: 1.0),
      );
      await tester.pump();

      expect(find.text('Atlas Performance Club'), findsOneWidget);
      expect(find.text('Open now · Closes at 10:00 PM'), findsOneWidget);
      expect(find.text('12 in gym · Moderate'), findsOneWidget);
      expect(find.textContaining('Diwali'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Tap top gym card trigger to open modal bottom sheet
      await tester.tap(find.byKey(const ValueKey('home-gym-info-trigger')));
      await tester.pumpAndSettle();

      expect(find.text('Live gym status'), findsOneWidget);
      expect(find.text('Verified'), findsNothing);
      expect(find.text('12 members in gym now'), findsOneWidget);
      expect(find.text('Moderate'), findsOneWidget);
      expect(find.text('Upcoming holidays & closures'), findsOneWidget);

      final sheetScrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('Call gym'),
        200,
        scrollable: sheetScrollable,
      );
      expect(find.text('Call gym'), findsOneWidget);
      expect(find.text('Directions'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Weekly hours'),
        200,
        scrollable: sheetScrollable,
      );
      expect(find.text('Weekly hours'), findsOneWidget);
      expect(find.text('Monday'), findsOneWidget);
      expect(find.text('Weekly off'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('About this gym'),
        200,
        scrollable: sheetScrollable,
      );
      await tester.tap(find.text('About this gym'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Squat Racks'),
        200,
        scrollable: sheetScrollable,
      );
      expect(find.text('Squat Racks'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Coach Vikram'),
        200,
        scrollable: sheetScrollable,
      );
      expect(find.text('Coach Vikram'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Indiranagar Club'),
        200,
        scrollable: sheetScrollable,
      );
      expect(find.text('Branches (2)'), findsOneWidget);
      expect(find.text('Indiranagar Club'), findsOneWidget);
      expect(find.text('4 in gym · Quiet'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Close sheet
      await tester.tap(find.byTooltip('Close gym details'));
      await tester.pumpAndSettle();

      // 3. Large text scale (2.0x) on narrow viewport renders with zero overflow
      await tester.pumpWidget(
        buildHome(size: const Size(375, 812), textScale: 2.0),
      );
      await tester.pump();
      expect(find.text('12 in gym · Moderate'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showMemberGymDetailsSheet loads from repository, handles holiday & unconfigured states, and refreshes',
    (tester) async {
      var currentPayload = _sampleGymDetailsPayload(
        state: 'holiday',
        label: 'Closed today',
        detail: 'Republic Day · Opens Thu at 6:00 AM',
        todayHours: null,
        count: 0,
        busynessLevel: 'quiet',
        busynessLabel: 'Quiet',
      );

      final fakeRepo = _FakeMemberRepository(
        MemberApiClient(),
        payloadBuilder: () async => {'data': currentPayload},
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(2.0),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showMemberGymDetailsSheet(
                    context,
                    repository: fakeRepo,
                    initialRelationship: const {
                      'gym': {'name': 'Atlas Performance Club'},
                      'branch': {
                        'name': 'Downtown Studio',
                        'city': 'Bengaluru',
                      },
                    },
                  ),
                  child: const Text('Open sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();

      expect(fakeRepo.fetchCalls, 1);
      expect(
        find.text('Closed today · Republic Day · Opens Thu at 6:00 AM'),
        findsOneWidget,
      );
      expect(find.text('0 members in gym now'), findsOneWidget);
      expect(find.text('Quiet'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Switch to unconfigured hours and tap refresh
      currentPayload = _sampleGymDetailsPayload(
        state: 'unconfigured',
        label: 'Hours not set',
        detail: '',
        todayHours: null,
        count: 1,
        busynessLevel: 'quiet',
        busynessLabel: 'Quiet',
        upcomingClosures: const [],
      );

      await tester.tap(find.byTooltip('Refresh gym details'));
      await tester.pumpAndSettle();

      expect(fakeRepo.fetchCalls, 2);
      expect(find.text('Hours not set'), findsOneWidget);
      expect(find.text('1 member in gym now'), findsOneWidget);
      expect(find.text('Upcoming holidays & closures'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
