import 'package:flutter/material.dart';
import 'package:flutter_admin_app/core/models/session_models.dart';
import 'package:flutter_admin_app/core/network/api_client.dart';
import 'package:flutter_admin_app/core/theme/app_theme.dart';
import 'package:flutter_admin_app/features/admin/admin_repository.dart';
import 'package:flutter_admin_app/features/admin/communications_workspace.dart';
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
  permissions: ['communications.view', 'communications.manage'],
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

class _CommTestRepository extends AdminRepository {
  _CommTestRepository()
    : super(ApiClient(token: 'test-token', onUnauthorized: () async {}));

  @override
  int? get activeGymId => 10;

  @override
  int? get activeBranchId => 20;

  Map<String, dynamic>? createdCampaignPayload;
  Map<String, dynamic>? savedAutomationPayload;
  Map<String, dynamic>? createdTemplatePayload;
  String? lastReplyBody;

  @override
  Future<PaginatedResponse<Map<String, dynamic>>> fetchCollection(
    String path, {
    int page = 1,
    int perPage = 15,
    Map<String, dynamic>? queryParameters,
  }) async {
    if (path == '/gym/members') {
      return const PaginatedResponse(
        items: [
          {'id': 101, 'name': 'Aarav Sharma', 'email': 'aarav@gym.test'},
          {'id': 102, 'name': 'Meera Nair', 'email': 'meera@gym.test'},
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
  Future<Map<String, dynamic>> fetchWhatsAppConnection(String role) async => {
    'account': {
      'status': 'connected',
      'business_name': 'Atlas Iron WA',
      'phone_numbers': [
        {'id': 1, 'display_phone_number': '+91 98765 00001'},
      ],
      'templates': [
        {
          'id': 301,
          'name': 'membership_renewal_alert',
          'category': 'utility',
          'language': 'en_US',
          'status': 'approved',
          'components': [
            {
              'type': 'BODY',
              'text': 'Hi {{1}}, your membership renews soon.',
            },
          ],
        },
      ],
    },
  };

  @override
  Future<List<Map<String, dynamic>>> fetchCommunicationCampaigns(
    String role,
  ) async => [
    {
      'id': 401,
      'name': 'Weekend bootcamp invite',
      'status': 'draft',
      'audience_type': 'gym',
      'recipients_count': 42,
      'channels': {
        'in_app': {'title': 'Bootcamp', 'body': 'Join at 7 AM'},
      },
      'created_at': '2026-12-07T08:00:00Z',
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchCommunicationAutomations(
    String role,
  ) async => [
    {
      'id': 501,
      'notification_type': 'membership_expiry',
      'is_enabled': true,
      'in_app_enabled': true,
      'whatsapp_enabled': true,
      'whatsapp_template_id': 301,
      'configuration': {
        'template_parameter_values': ['{member_name}'],
      },
    },
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchCommunicationNotificationTypes(
    String role,
  ) async => [
    {'value': 'membership_expiry', 'label': 'Membership Expiry'},
    {'value': 'payment_due', 'label': 'Payment Due'},
  ];

  @override
  Future<List<Map<String, dynamic>>> fetchWhatsAppInbox(String role) async => [
    {
      'id': 601,
      'contact_name': 'Aarav Sharma',
      'contact_wa_id': '919876543210',
      'status': 'open',
      'messages_count': 2,
      'last_message_preview': 'Can I freeze my plan next week?',
      'service_window_expires_at': DateTime.now()
          .toUtc()
          .add(const Duration(hours: 12))
          .toIso8601String(),
    },
  ];

  @override
  Future<Map<String, dynamic>> fetchWhatsAppConversation(
    String role,
    int conversationId,
  ) async => {
    'conversation': {
      'id': conversationId,
      'contact_name': 'Aarav Sharma',
      'contact_wa_id': '919876543210',
      'status': 'open',
      'service_window_expires_at': DateTime.now()
          .toUtc()
          .add(const Duration(hours: 12))
          .toIso8601String(),
    },
    'messages': {
      'data': [
        {
          'id': 1,
          'direction': 'inbound',
          'body': 'Can I freeze my plan next week?',
          'created_at': '2026-12-07T09:00:00Z',
        },
      ],
    },
  };

  @override
  Future<Map<String, dynamic>> createCommunicationCampaign(
    String role,
    Map<String, dynamic> payload,
  ) async {
    createdCampaignPayload = payload;
    return {'id': 402, ...payload};
  }

  @override
  Future<void> replyToWhatsAppConversation(
    String role,
    int conversationId, {
    String? body,
    int? templateId,
    List<String>? templateParameters,
  }) async {
    lastReplyBody = body;
  }

  @override
  Future<void> saveCommunicationAutomation(
    String role,
    Map<String, dynamic> payload,
  ) async {
    savedAutomationPayload = payload;
  }

  @override
  Future<void> createWhatsAppTemplate(
    String role,
    Map<String, dynamic> payload,
  ) async {
    createdTemplatePayload = payload;
  }
}

void main() {
  testWidgets(
    'CommunicationsWorkspace renders tabs, Attendance-style cards, sheets, and validations on 360px',
    (tester) async {
      _setPhoneViewport(tester);
      final repo = _CommTestRepository();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(),
          home: Scaffold(
            body: CommunicationsWorkspace(
              appUser: _ownerUser(),
              repository: repo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Active'), findsWidgets);
      expect(find.text('Campaigns'), findsWidgets);
      expect(find.text('Weekend bootcamp invite'), findsOneWidget);

      // 1) Campaigns tab: open New campaign, validate, select members via Attendance picker, submit.
      await tester.tap(find.text('New campaign'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create draft campaign'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a campaign name.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Campaign name *'),
        'Selected VIP Offer',
      );
      await tester.tap(find.text('All gym members').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Selected members').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Select members'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Aarav Sharma').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use 1 member'));
      await tester.pumpAndSettle();

      final titleField = find.widgetWithText(TextField, 'Notification title *');
      await tester.ensureVisible(titleField);
      await tester.enterText(titleField, 'VIP Upgrade');
      final messageField = find.widgetWithText(TextField, 'Message *');
      await tester.ensureVisible(messageField);
      await tester.enterText(messageField, 'Claim 15% off renewal today.');
      await tester.tap(find.text('Create draft campaign'));
      await tester.pumpAndSettle();

      expect(repo.createdCampaignPayload?['name'], 'Selected VIP Offer');
      expect(repo.createdCampaignPayload?['audience_type'], 'selected_members');
      expect(repo.createdCampaignPayload?['member_ids'], [101]);

      // 2) Inbox tab: open thread, validate empty reply, send reply.
      await tester.tap(
        find.descendant(
          of: find.byType(AtlasPillTabBar),
          matching: find.text('Inbox'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Aarav Sharma'), findsOneWidget);
      await tester.tap(find.text('Open thread'));
      await tester.pumpAndSettle();
      expect(find.text('24h window open'), findsOneWidget);

      await tester.tap(find.text('Send reply'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a reply message.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Reply inside the 24-hour service window',
        ),
        'Yes, I can help schedule your freeze.',
      );
      await tester.tap(find.text('Send reply'));
      await tester.pumpAndSettle();
      expect(repo.lastReplyBody, 'Yes, I can help schedule your freeze.');

      // 3) Automations tab: configure and save existing rule.
      final automationsTab = find.descendant(
        of: find.byType(AtlasPillTabBar),
        matching: find.text('Automations'),
      );
      await tester.ensureVisible(automationsTab);
      await tester.pumpAndSettle();
      await tester.tap(automationsTab);
      await tester.pumpAndSettle();
      expect(find.text('Membership Expiry'), findsOneWidget);
      await tester.tap(find.text('Configure'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save rule'));
      await tester.pumpAndSettle();
      expect(repo.savedAutomationPayload?['notification_type'], 'membership_expiry');

      // 4) WhatsApp tab: validate invalid template name and create template.
      final whatsappTab = find.descendant(
        of: find.byType(AtlasPillTabBar),
        matching: find.text('WhatsApp'),
      );
      await tester.ensureVisible(whatsappTab);
      await tester.pumpAndSettle();
      await tester.tap(whatsappTab);
      await tester.pumpAndSettle();
      expect(find.text('Atlas Iron WA'), findsOneWidget);
      expect(find.text('membership_renewal_alert'), findsOneWidget);

      await tester.tap(find.text('New template'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Template name (lowercase_with_underscores) *',
        ),
        'Bad Name!',
      );
      await tester.tap(find.text('Submit to Meta'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Template name must contain only lowercase letters, numbers, and underscores.',
        ),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Template name (lowercase_with_underscores) *',
        ),
        'freeze_confirmation',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Message body *'),
        'Hi {{1}}, your freeze is approved.',
      );
      await tester.tap(find.text('Submit to Meta'));
      await tester.pumpAndSettle();
      expect(repo.createdTemplatePayload?['name'], 'freeze_confirmation');
      expect(tester.takeException(), isNull);
    },
  );
}
