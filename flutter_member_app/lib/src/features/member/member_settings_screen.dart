import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/guides.dart';
import 'package:gym_flutter_core/gym_flutter_core.dart'
    show
        AccountPageScaffold,
        AccountIdentity,
        AccountSection,
        AccountRow,
        PrivacyConsentPage,
        PrivacyRequestsPage,
        confirmAccountAction;
import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
import '../auth/session_controller.dart';

class MemberSettingsScreen extends StatelessWidget {
  const MemberSettingsScreen({
    super.key,
    required this.session,
    required this.onOpenProfile,
    required this.onOpenMembership,
    required this.onOpenAttendance,
  });

  final MemberSessionController session;
  final Future<void> Function() onOpenProfile;
  final Future<void> Function() onOpenMembership;
  final Future<void> Function() onOpenAttendance;

  static Future<void> openPrivacyPolicy(BuildContext context) async {
    final baseUri = Uri.tryParse(MemberConfig.apiBaseUrl);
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
    final baseUri = Uri.tryParse(MemberConfig.apiBaseUrl);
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
    final session = this.session;
    final user = session.user;
    final base = Uri.tryParse(MemberConfig.apiBaseUrl);
    String webUrl(String path) => base?.resolve(path).toString() ?? path;
    Future<void> open(String path, String label) =>
        _openLink(context, webUrl(path), label);

    return AccountPageScaffold(
      title: 'Account & privacy',
      children: [
        AccountIdentity(
          name: user?.name.trim().isNotEmpty == true ? user!.name : 'Member',
          email: user?.email,
          onView: onOpenProfile,
        ),
        GuideTarget(
          id: 'member_settings_v1/account',
          child: AccountSection(
            title: 'Membership & training',
            children: [
              AccountRow(
                icon: Icons.workspace_premium_outlined,
                title: 'Membership',
                onTap: onOpenMembership,
              ),
              AccountRow(
                icon: Icons.fact_check_outlined,
                title: 'Activity History',
                subtitle: 'Check-ins, attendance, and automatic gym visits',
                onTap: onOpenAttendance,
              ),
            ],
          ),
        ),
        GuideTarget(
          id: 'member_settings_v1/privacy',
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
              onTap: () => _confirmLogout(context),
            ),
            AccountRow(
              icon: Icons.person_remove_outlined,
              title: 'Delete Account',
              destructive: true,
              onTap: () => _confirmAccountDeletion(
                context,
                webUrl('/account-deletion?app=member'),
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

  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await confirmAccountAction(
      context,
      title: 'Sign out?',
      message:
          'You’ll need to sign in again to access your account on this device.',
      confirm: 'Sign out',
      cancel: 'Stay signed in',
    );

    if (confirmed && context.mounted) {
      await session.logout();
      if (context.mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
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
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label link copied.')));
  }
}

Future<void> _openConsentManager(
  BuildContext context,
  MemberSessionController session,
) async {
  final items = (session.consentState['items'] as List<dynamic>? ?? const [])
      .whereType<Map>()
      .map((value) {
        final item = Map<String, dynamic>.from(value);
        if (item['purpose'] == 'biometric_attendance') {
          item['description'] =
              'Use biometric identifiers to record gym visits when your gym offers it.';
        }
        return item;
      })
      .toList();
  final withdrewRequired = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => PrivacyConsentPage(
        appName: 'Gym Atlas',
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
  MemberSessionController session,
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
