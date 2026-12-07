import 'package:flutter/material.dart';
import 'package:gym_flutter_core/guides.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show
        AccountPageScaffold,
        AccountIdentity,
        AccountSection,
        AccountRow,
        PrivacyConsentPage,
        PrivacyRequestsPage,
        confirmAccountAction;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../auth/session_controller.dart';

class TrainerSettingsScreen extends StatelessWidget {
  const TrainerSettingsScreen({super.key, required this.onViewProfile});

  final Future<void> Function() onViewProfile;

  static Future<void> openPrivacyPolicy(BuildContext context) async {
    final baseUri = Uri.tryParse(TrainerConfig.apiBaseUrl);
    final uri = baseUri == null
        ? Uri.parse('/privacy-policy')
        : Uri(
            scheme: baseUri.scheme,
            host: baseUri.host,
            port: baseUri.hasPort ? baseUri.port : null,
            path: '/privacy-policy',
          );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> openTermsOfService(BuildContext context) async {
    final baseUri = Uri.tryParse(TrainerConfig.apiBaseUrl);
    final uri = baseUri == null
        ? Uri.parse('/terms')
        : Uri(
            scheme: baseUri.scheme,
            host: baseUri.host,
            port: baseUri.hasPort ? baseUri.port : null,
            path: '/terms',
          );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<TrainerSessionController>();
    final user = session.user;
    final base = Uri.tryParse(TrainerConfig.apiBaseUrl);
    String webUrl(String path) => base?.resolve(path).toString() ?? path;
    Future<void> open(String path, String label) =>
        _openLink(context, webUrl(path), label);

    return AccountPageScaffold(
      title: 'Account & privacy',
      children: [
        GuideTarget(
          id: 'trainer_settings_v1/profile',
          child: AccountIdentity(
            name: user?.name.trim().isNotEmpty == true ? user!.name : 'Trainer',
            email: user?.email,
            onView: onViewProfile,
          ),
        ),
        GuideTarget(
          id: 'trainer_settings_v1/privacy',
          child: AccountSection(
            title: 'Privacy',
            children: [
              AccountRow(
                icon: Icons.shield_outlined,
                title: 'Privacy & consent',
                subtitle: 'Manage what you share',
                onTap: () => _openConsentManager(context, session),
              ),
              AccountRow(
                icon: Icons.manage_accounts_outlined,
                title: 'Your privacy requests',
                subtitle: 'Send a request or track its status',
                onTap: () => _openPrivacyRequests(context, session),
              ),
            ],
          ),
        ),
        AccountSection(
          title: 'Help & Legal',
          children: [
            AccountRow(
              icon: Icons.help_outline_rounded,
              title: 'Help & FAQ',
              external: true,
              onTap: () => open('/faq', 'Help and FAQ'),
            ),
            AccountRow(
              icon: Icons.support_agent_rounded,
              title: 'Contact Us',
              external: true,
              onTap: () => open('/contact', 'Contact page'),
            ),
            AccountRow(
              icon: Icons.policy_outlined,
              title: 'Privacy Policy',
              external: true,
              onTap: () => open('/privacy-policy', 'Privacy policy'),
            ),
            AccountRow(
              icon: Icons.gavel_rounded,
              title: 'Terms of Service',
              external: true,
              onTap: () => open('/terms', 'Terms'),
            ),
          ],
        ),
        AccountSection(
          title: 'Account Controls',
          children: [
            AccountRow(
              icon: Icons.logout_rounded,
              title: 'Logout',
              onTap: () => _confirmLogout(context, session),
            ),
            AccountRow(
              icon: Icons.person_remove_outlined,
              title: 'Delete Account',
              destructive: true,
              onTap: () => _confirmAccountDeletion(
                context,
                webUrl('/account-deletion?app=trainer'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _confirmAccountDeletion(
    BuildContext context,
    String deletionUrl,
  ) async {
    final confirmed = await confirmAccountAction(
      context,
      title: 'Review account deletion?',
      message:
          'The next page explains which data is deleted and how to submit a request.',
      confirm: 'Review deletion',
      destructive: true,
    );
    if (confirmed && context.mounted) {
      await _openLink(context, deletionUrl, 'Account deletion page');
    }
  }

  Future<void> _openLink(
    BuildContext context,
    String value,
    String label,
  ) async {
    final uri = Uri.tryParse(value);
    final opened =
        uri != null &&
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (opened || !context.mounted) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$label link copied.')));
    }
  }

  Future<void> _confirmLogout(
    BuildContext context,
    TrainerSessionController session,
  ) async {
    final confirmed = await confirmAccountAction(
      context,
      title: 'Sign out?',
      message:
          'You’ll need to sign in again to access your account on this device.',
      confirm: 'Sign out',
      cancel: 'Stay signed in',
    );

    if (!confirmed || !context.mounted) {
      return;
    }
    await session.logout();
    if (context.mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }
}

Future<void> _openConsentManager(
  BuildContext context,
  TrainerSessionController session,
) async {
  final items = (session.consentState['items'] as List<dynamic>? ?? const [])
      .whereType<Map>()
      .map((value) => Map<String, dynamic>.from(value))
      .where(
        (item) =>
            item['required'] == true ||
            const {
              'photos',
              'notifications',
              'whatsapp',
            }.contains(item['purpose']),
      )
      .toList();
  final withdrewRequired = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => PrivacyConsentPage(
        appName: 'Gym Atlas Coach',
        items: items,
        onGrant: session.grantConsent,
        onWithdraw: session.withdrawConsent,
      ),
    ),
  );
  if (withdrewRequired == true && context.mounted) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

Future<void> _openPrivacyRequests(
  BuildContext context,
  TrainerSessionController session,
) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => PrivacyRequestsPage(
        fetchRequests: () async {
          final response = await session.client.get('/public/privacy/requests');
          return (response['data'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();
        },
        submitRequest: (type, details) async {
          await session.client.post(
            '/public/privacy/requests',
            data: {'type': type, if (details != null) 'details': details},
          );
        },
      ),
    ),
  );
}
