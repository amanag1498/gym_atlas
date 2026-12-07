import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

class GymSettingsWorkspace extends StatefulWidget {
  const GymSettingsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    required this.visibleDestinationTitles,
    required this.onOpenNotificationPreferences,
    required this.onOpenSection,
    this.onOpenPrivacyConsents,
    this.onOpenPrivacyRequests,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Set<String> visibleDestinationTitles;
  final Future<void> Function() onOpenNotificationPreferences;
  final ValueChanged<String> onOpenSection;
  final Future<void> Function()? onOpenPrivacyConsents;
  final Future<void> Function()? onOpenPrivacyRequests;

  @override
  State<GymSettingsWorkspace> createState() => _GymSettingsWorkspaceState();
}

class _GymSettingsWorkspaceState extends State<GymSettingsWorkspace> {
  static const int _maxBillingNoteLength = 5000;

  static const _permissionGroups = <({
    String title,
    List<({String key, String label, String description})> items,
  })>[
    (
      title: 'Billing & fees',
      items: [
        (
          key: 'view_billing',
          label: 'View billing',
          description: 'View invoices, dues, and collection totals.',
        ),
        (
          key: 'collect_payment',
          label: 'Collect payment',
          description: 'Record fee payments against memberships.',
        ),
        (
          key: 'edit_custom_fee',
          label: 'Edit custom fee',
          description: 'Override plan fees and apply discounts.',
        ),
      ],
    ),
    (
      title: 'Operations',
      items: [
        (
          key: 'manage_attendance',
          label: 'Manage attendance',
          description: 'Check in/out members and review corrections.',
        ),
        (
          key: 'manage_members',
          label: 'Manage members',
          description: 'Create, edit, and assign memberships.',
        ),
        (
          key: 'manage_trainers',
          label: 'Manage trainers',
          description: 'Assign coaches and review trainer profiles.',
        ),
      ],
    ),
    (
      title: 'Team & communication',
      items: [
        (
          key: 'send_announcements',
          label: 'Send announcements',
          description: 'Broadcast notices to branch members.',
        ),
        (
          key: 'view_reports',
          label: 'View reports',
          description: 'Access revenue, dues, and attendance reports.',
        ),
        (
          key: 'manage_staff',
          label: 'Manage staff',
          description: 'Invite staff members and configure permissions.',
        ),
      ],
    ),
  ];

  static final Set<String> _allowedPermissionKeys = _permissionGroups
      .expand((group) => group.items.map((item) => item.key))
      .toSet();

  final TextEditingController _billingController = TextEditingController();

  int _tab = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _successMessage;
  String? _billingValidationError;

  bool _preventDuplicateCheckIns = true;
  bool _transactionalEmailsEnabled = true;
  List<Map<String, dynamic>> _recentEmailDeliveries = const [];
  Set<String> _staffPermissionDefaults = <String>{};

  bool _initialPreventDuplicate = true;
  bool _initialTransactionalEmails = true;
  String _initialBillingNote = '';
  Set<String> _initialPermissions = <String>{};

  bool get _hasChanges =>
      _preventDuplicateCheckIns != _initialPreventDuplicate ||
      _transactionalEmailsEnabled != _initialTransactionalEmails ||
      _billingController.text.trim() != _initialBillingNote ||
      !setEquals(_staffPermissionDefaults, _initialPermissions);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _billingController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final settings = await widget.repository.fetchGymSettings();
      if (!mounted) return;
      final note = settings['billing_settings_placeholder']?.toString() ?? '';
      final dupRule = settings['attendance_duplicate_checkin_rule'] == true;
      final emailsOn = settings['transactional_email_enabled'] != false;
      final perms =
          (settings['staff_permission_defaults'] as List<dynamic>? ?? const [])
              .map((entry) => entry.toString())
              .where(_allowedPermissionKeys.contains)
              .toSet();
      final deliveries =
          (settings['recent_email_deliveries'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList();

      _billingController.text = note;
      setState(() {
        _preventDuplicateCheckIns = dupRule;
        _transactionalEmailsEnabled = emailsOn;
        _recentEmailDeliveries = deliveries;
        _staffPermissionDefaults = perms;
        _initialPreventDuplicate = dupRule;
        _initialTransactionalEmails = emailsOn;
        _initialBillingNote = note.trim();
        _initialPermissions = Set<String>.from(perms);
        _billingValidationError = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _save() async {
    final trimmedNote = _billingController.text.trim();
    if (trimmedNote.length > _maxBillingNoteLength) {
      setState(() {
        _tab = 0;
        _billingValidationError =
            'Billing notes must be $_maxBillingNoteLength characters or fewer.';
      });
      return;
    }

    setState(() {
      _saving = true;
      _successMessage = null;
      _billingValidationError = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.repository.updateGymSettings({
        'attendance_duplicate_checkin_rule': _preventDuplicateCheckIns,
        'transactional_email_enabled': _transactionalEmailsEnabled,
        'billing_settings_placeholder':
            trimmedNote.isEmpty ? null : trimmedNote,
        'staff_permission_defaults': _staffPermissionDefaults.toList(),
      });
      if (!mounted) return;
      setState(() {
        _initialPreventDuplicate = _preventDuplicateCheckIns;
        _initialTransactionalEmails = _transactionalEmailsEnabled;
        _initialBillingNote = trimmedNote;
        _initialPermissions = Set<String>.from(_staffPermissionDefaults);
        _successMessage = 'Settings saved successfully.';
      });
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Gym settings updated successfully.')),
        );
    } catch (error) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(content: Text(userFacingError(error))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading &&
        _recentEmailDeliveries.isEmpty &&
        _billingController.text.isEmpty;
    final theme = Theme.of(context).textTheme;
    final billingLength = _billingController.text.length;

    return SafeArea(
      top: false,
      child: AsyncStateView(
        isLoading: waiting,
        error: _error,
        onRetry: _load,
        loadingChild: const LoadingState(label: 'Loading gym settings...'),
        child: RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TeamRosterSummary(
                      metrics: {
                        'Email': _transactionalEmailsEnabled ? 'On' : 'Off',
                        'Dup. guard': _preventDuplicateCheckIns ? 'On' : 'Off',
                        'Staff perms': '${_staffPermissionDefaults.length} / 9',
                      },
                    ),
                    const Divider(height: 1, color: AppColors.stroke),
                    const SizedBox(height: 12),
                    GradientButton(
                      label: _saving ? 'Saving...' : 'Save settings',
                      icon: Icons.save_rounded,
                      loading: _saving,
                      expanded: true,
                      onPressed: _saving ? null : _save,
                    ),
                    if (_hasChanges || _successMessage != null) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (_hasChanges)
                            const StatusBadge(
                              label: 'Unsaved changes',
                              color: AppColors.warning,
                              icon: Icons.edit_notifications_outlined,
                            ),
                          if (_successMessage != null)
                            StatusBadge(
                              label: _successMessage!,
                              color: AppColors.success,
                              icon: Icons.check_circle_rounded,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    AtlasPillTabBar(
                      surface: AppColors.surfaceOverlay,
                      borderColor: AppColors.stroke,
                      expand: true,
                      children: [
                        AtlasPillTab(
                          label: 'Policies',
                          icon: Icons.tune_rounded,
                          active: _tab == 0,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 0),
                        ),
                        AtlasPillTab(
                          label: 'Permissions',
                          icon: Icons.admin_panel_settings_outlined,
                          active: _tab == 1,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 1),
                        ),
                        AtlasPillTab(
                          label: 'Account',
                          icon: Icons.manage_accounts_outlined,
                          active: _tab == 2,
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setState(() => _tab = 2),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                  ],
                ),
              ),
              if (_tab == 0)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      MemberSheetPanel(
                        title: 'Attendance policy',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            Material(
                              color: Colors.transparent,
                              child: SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Prevent duplicate same-day check-ins',
                                ),
                                subtitle: const Text(
                                  'Block repeat same-day check-ins unless an admin records a correction.',
                                ),
                                value: _preventDuplicateCheckIns,
                                onChanged: _saving
                                    ? null
                                    : (v) => setState(
                                        () => _preventDuplicateCheckIns = v,
                                      ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: AppColors.info.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: AppColors.info.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.schedule_rounded,
                                    size: 16,
                                    color: AppColors.info,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'System auto-checkout: open visits are automatically marked out after 2 hours max.',
                                      style: theme.bodySmall?.copyWith(
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      MemberSheetPanel(
                        title: 'Member emails',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: [
                            Material(
                              color: Colors.transparent,
                              child: SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Send transactional emails'),
                                subtitle: const Text(
                                  'Controls member invitations, trial updates, payment receipts, and renewal reminders.',
                                ),
                                value: _transactionalEmailsEnabled,
                                onChanged: _saving
                                    ? null
                                    : (v) => setState(
                                        () => _transactionalEmailsEnabled = v,
                                      ),
                              ),
                            ),
                            const Divider(height: 4, color: AppColors.stroke),
                            Text('Recent email deliveries', style: theme.labelLarge),
                            if (_recentEmailDeliveries.isEmpty)
                              Text(
                                'No transactional email has been recorded yet.',
                                style: theme.bodySmall,
                              )
                            else
                              for (final delivery in _recentEmailDeliveries)
                                _EmailDeliveryTile(delivery: delivery),
                          ],
                        ),
                      ),
                      MemberSheetPanel(
                        title: 'Billing & invoice notes',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            TextFormField(
                              controller: _billingController,
                              minLines: 4,
                              maxLines: 6,
                              onChanged: (_) => setState(() {
                                if (_billingController.text.trim().length <=
                                    _maxBillingNoteLength) {
                                  _billingValidationError = null;
                                }
                              }),
                              decoration: InputDecoration(
                                labelText: 'Billing notes',
                                hintText:
                                    'Capture internal billing instructions, invoice footer notes, or front-desk collection guidelines.',
                                errorText: _billingValidationError,
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: Text(
                                '$billingLength / 5,000',
                                style: theme.labelSmall?.copyWith(
                                  color: billingLength > _maxBillingNoteLength
                                      ? AppColors.error
                                      : AppColors.textMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else if (_tab == 1)
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Default staff permissions',
                              style: theme.titleMedium,
                            ),
                          ),
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => setState(
                                    () => _staffPermissionDefaults = Set<String>.from(
                                      _allowedPermissionKeys,
                                    ),
                                  ),
                            child: const Text('Select all'),
                          ),
                          if (_staffPermissionDefaults.isNotEmpty)
                            TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => setState(
                                      _staffPermissionDefaults.clear,
                                    ),
                              child: const Text('Clear'),
                            ),
                        ],
                      ),
                      for (final group in _permissionGroups)
                        MemberSheetPanel(
                          title: group.title,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 8,
                            children: [
                              for (final item in group.items)
                                _PermissionTile(
                                  label: item.label,
                                  description: item.description,
                                  selected: _staffPermissionDefaults.contains(
                                    item.key,
                                  ),
                                  onTap: _saving
                                      ? null
                                      : () => setState(() {
                                          if (_staffPermissionDefaults.contains(
                                            item.key,
                                          )) {
                                            _staffPermissionDefaults.remove(
                                              item.key,
                                            );
                                          } else {
                                            _staffPermissionDefaults.add(
                                              item.key,
                                            );
                                          }
                                        }),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      MemberSheetPanel(
                        title: 'Quick destinations',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _ShortcutNavRow(
                              icon: Icons.notifications_active_rounded,
                              color: AppColors.primary,
                              title: 'Notification Preferences',
                              subtitle:
                                  'Choose which attendance and renewal alerts you receive.',
                              onTap: widget.onOpenNotificationPreferences,
                            ),
                            if (widget.visibleDestinationTitles.contains(
                              'Gym Profile',
                            )) ...[
                              const Divider(height: 1, color: AppColors.stroke),
                              _ShortcutNavRow(
                                icon: Icons.store_mall_directory_rounded,
                                color: AppColors.info,
                                title: 'Gym Profile',
                                subtitle:
                                    'Edit brand identity, location, hours, and photos.',
                                onTap: () =>
                                    widget.onOpenSection('Gym Profile'),
                              ),
                            ],
                            if (widget.visibleDestinationTitles.contains(
                              'Public Listing',
                            )) ...[
                              const Divider(height: 1, color: AppColors.stroke),
                              _ShortcutNavRow(
                                icon: Icons.travel_explore_rounded,
                                color: AppColors.success,
                                title: 'Public Listing',
                                subtitle:
                                    'Manage discovery visibility, pricing, and trial CTA.',
                                onTap: () =>
                                    widget.onOpenSection('Public Listing'),
                              ),
                            ],
                            if (widget.visibleDestinationTitles.contains(
                              'Staff',
                            )) ...[
                              const Divider(height: 1, color: AppColors.stroke),
                              _ShortcutNavRow(
                                icon: Icons.badge_rounded,
                                color: AppColors.warning,
                                title: 'Staff & Permissions',
                                subtitle:
                                    'Assign roles and custom permissions per staff member.',
                                onTap: () => widget.onOpenSection('Staff'),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (widget.onOpenPrivacyConsents != null ||
                          widget.onOpenPrivacyRequests != null)
                        MemberSheetPanel(
                          title: 'Privacy & account',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (widget.onOpenPrivacyConsents != null)
                                _ShortcutNavRow(
                                  icon: Icons.verified_user_outlined,
                                  color: AppColors.primary,
                                  title: 'Privacy & Consent',
                                  subtitle:
                                      'Review your active operational and communication consents.',
                                  onTap: widget.onOpenPrivacyConsents!,
                                ),
                              if (widget.onOpenPrivacyConsents != null &&
                                  widget.onOpenPrivacyRequests != null)
                                const Divider(
                                  height: 1,
                                  color: AppColors.stroke,
                                ),
                              if (widget.onOpenPrivacyRequests != null)
                                _ShortcutNavRow(
                                  icon: Icons.privacy_tip_outlined,
                                  color: AppColors.error,
                                  title: 'Data & Account Deletion',
                                  subtitle:
                                      'Submit an export or account deletion privacy request.',
                                  onTap: widget.onOpenPrivacyRequests!,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmailDeliveryTile extends StatelessWidget {
  const _EmailDeliveryTile({required this.delivery});

  final Map<String, dynamic> delivery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final status = (delivery['status']?.toString() ?? 'sent').toLowerCase();
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  delivery['subject']?.toString() ?? 'Transactional Email',
                  style: theme.titleSmall,
                ),
                Text(
                  [
                    if (delivery['recipient_email'] != null)
                      delivery['recipient_email'].toString(),
                    if (delivery['created_at'] ?? delivery['sent_at']
                        case final dt?)
                      prettyDateTime(dt),
                  ].join(' · '),
                  style: theme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusBadge(
            label: _sLabel(status),
            color: AppColors.statusColor(status),
          ),
        ],
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    required this.label,
    required this.description,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String description;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.08)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(label, style: theme.titleSmall),
                    Text(description, style: theme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortcutNavRow extends StatelessWidget {
  const _ShortcutNavRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(title, style: theme.titleSmall),
                    Text(subtitle, style: theme.bodySmall),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _sLabel(Object? value) {
  final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}
