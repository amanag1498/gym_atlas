import 'dart:async';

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
import 'package:url_launcher/url_launcher.dart';

import '../../core/user_facing_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../core/config.dart';
import '../auth/session_controller.dart';
import 'member_repository.dart';

class MemberSettingsScreen extends StatelessWidget {
  const MemberSettingsScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.onOpenProfile,
    required this.onOpenMembership,
    required this.onOpenAttendance,
    required this.onPreferencesChanged,
  });

  final MemberRepository repository;
  final MemberSessionController session;
  final Future<void> Function() onOpenProfile;
  final Future<void> Function() onOpenMembership;
  final Future<void> Function() onOpenAttendance;
  final Future<void> Function() onPreferencesChanged;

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
              AccountRow(
                icon: Icons.insights_rounded,
                title: 'Progress & Reminders',
                onTap: () => _openWorkoutProgressSettings(context),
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

  Future<void> _openWorkoutProgressSettings(BuildContext context) async {
    Map<String, dynamic> preferences = const {};
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 18),
                Flexible(child: Text('Loading progress settings...')),
              ],
            ),
          ),
        ),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    try {
      final response = await repository.fetchWorkoutPreferences();
      preferences = Map<String, dynamic>.from(
        response['data'] as Map? ?? const <String, dynamic>{},
      );
    } catch (exception) {
      if (!context.mounted) {
        return;
      }
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      return;
    } finally {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    if (!context.mounted) {
      return;
    }

    final target = TextEditingController(
      text: preferences['target_weight_kg']?.toString() ?? '',
    );
    final minutes = TextEditingController(
      text: preferences['reminder_minutes_before']?.toString() ?? '60',
    );
    final workoutTimeValue =
        preferences['default_workout_time']?.toString() ?? '18:00';
    final workoutTime = TextEditingController(
      text: workoutTimeValue.length >= 5
          ? workoutTimeValue.substring(0, 5)
          : '18:00',
    );
    final quietStartValue = preferences['quiet_hours_start']?.toString() ?? '';
    final quietEndValue = preferences['quiet_hours_end']?.toString() ?? '';
    final quietStart = TextEditingController(
      text: quietStartValue.length >= 5 ? quietStartValue.substring(0, 5) : '',
    );
    final quietEnd = TextEditingController(
      text: quietEndValue.length >= 5 ? quietEndValue.substring(0, 5) : '',
    );
    var showGoal = preferences['show_weight_goal'] != false;
    var reminderEnabled =
        preferences['scheduled_workout_reminder_enabled'] == true;
    var missedFollowUp =
        preferences['missed_workout_follow_up_enabled'] == true;
    var streakEncouragement =
        preferences['streak_encouragement_enabled'] == true;
    final formKey = GlobalKey<FormState>();

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Progress & reminders'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Weight goal',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: target,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Target weight (kg)',
                        helperText: 'Leave blank to clear the goal.',
                      ),
                      validator: (value) {
                        final trimmed = value?.trim() ?? '';
                        if (trimmed.isEmpty) return null;
                        final parsed = double.tryParse(trimmed);
                        if (parsed == null || parsed < 20 || parsed > 500) {
                          return 'Enter a weight between 20 and 500 kg.';
                        }
                        return null;
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show goal on chart'),
                      subtitle: const Text(
                        'Display the target beside your weight trend.',
                      ),
                      value: showGoal,
                      onChanged: (value) =>
                          setDialogState(() => showGoal = value),
                    ),
                    const Divider(height: 28),
                    Text(
                      'Workout reminders',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Scheduled workout reminders'),
                      subtitle: const Text(
                        'Remind me before my usual workout time.',
                      ),
                      value: reminderEnabled,
                      onChanged: (value) =>
                          setDialogState(() => reminderEnabled = value),
                    ),
                    if (reminderEnabled)
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: workoutTime,
                              readOnly: true,
                              onTap: () async {
                                await _pickClockTime(
                                  dialogContext,
                                  workoutTime,
                                );
                                setDialogState(() {});
                              },
                              decoration: const InputDecoration(
                                labelText: 'Workout time',
                                suffixIcon: Icon(Icons.schedule_rounded),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextFormField(
                              controller: minutes,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Minutes before',
                              ),
                              validator: (value) {
                                final parsed = int.tryParse(
                                  value?.trim() ?? '',
                                );
                                if (parsed == null ||
                                    parsed < 0 ||
                                    parsed > 10080) {
                                  return 'Use 0–10080';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Missed-workout follow-up'),
                      subtitle: const Text(
                        'Send a helpful follow-up after a missed session.',
                      ),
                      value: missedFollowUp,
                      onChanged: (value) =>
                          setDialogState(() => missedFollowUp = value),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Consistency encouragement'),
                      subtitle: const Text(
                        'Celebrate training streaks and consistency.',
                      ),
                      value: streakEncouragement,
                      onChanged: (value) =>
                          setDialogState(() => streakEncouragement = value),
                    ),
                    const Divider(height: 28),
                    Text(
                      'Quiet hours',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Optional. Reminders will wait until quiet hours end.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: quietStart,
                            readOnly: true,
                            onTap: () async {
                              await _pickClockTime(dialogContext, quietStart);
                              setDialogState(() {});
                            },
                            decoration: InputDecoration(
                              labelText: 'Start',
                              suffixIcon: quietStart.text.isEmpty
                                  ? const Icon(Icons.schedule_rounded)
                                  : IconButton(
                                      tooltip: 'Clear quiet start',
                                      onPressed: () =>
                                          setDialogState(quietStart.clear),
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            controller: quietEnd,
                            readOnly: true,
                            onTap: () async {
                              await _pickClockTime(dialogContext, quietEnd);
                              setDialogState(() {});
                            },
                            decoration: InputDecoration(
                              labelText: 'End',
                              suffixIcon: quietEnd.text.isEmpty
                                  ? const Icon(Icons.schedule_rounded)
                                  : IconButton(
                                      tooltip: 'Clear quiet end',
                                      onPressed: () =>
                                          setDialogState(quietEnd.clear),
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true) {
                  Navigator.pop(dialogContext, true);
                }
              },
              child: const Text('Save changes'),
            ),
          ],
        ),
      ),
    );

    try {
      if (save == true) {
        await repository.updateWorkoutPreferences({
          'target_weight_kg': target.text.trim().isEmpty
              ? null
              : double.tryParse(target.text.trim()),
          'show_weight_goal': showGoal,
          'scheduled_workout_reminder_enabled': reminderEnabled,
          'reminder_minutes_before': int.tryParse(minutes.text.trim()) ?? 60,
          'default_workout_time': workoutTime.text.trim(),
          'missed_workout_follow_up_enabled': missedFollowUp,
          'streak_encouragement_enabled': streakEncouragement,
          'quiet_hours_start': quietStart.text.trim().isEmpty
              ? null
              : quietStart.text.trim(),
          'quiet_hours_end': quietEnd.text.trim().isEmpty
              ? null
              : quietEnd.text.trim(),
          'timezone': 'Asia/Kolkata',
        });
        await onPreferencesChanged();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Workout progress settings updated.')),
          );
        }
      }
    } catch (exception) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      target.dispose();
      minutes.dispose();
      workoutTime.dispose();
      quietStart.dispose();
      quietEnd.dispose();
    }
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

  Future<void> _pickClockTime(
    BuildContext context,
    TextEditingController controller,
  ) async {
    final parts = controller.text.split(':');
    final initial = parts.length == 2
        ? TimeOfDay(
            hour: int.tryParse(parts[0])?.clamp(0, 23) ?? 18,
            minute: int.tryParse(parts[1])?.clamp(0, 59) ?? 0,
          )
        : const TimeOfDay(hour: 18, minute: 0);
    final selected = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: 'Choose time',
    );
    if (selected != null) {
      controller.text =
          '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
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
