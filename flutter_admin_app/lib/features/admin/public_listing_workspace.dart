import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

class PublicListingWorkspace extends StatefulWidget {
  const PublicListingWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    this.onOpenSection,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final ValueChanged<String>? onOpenSection;

  @override
  State<PublicListingWorkspace> createState() => _PublicListingWorkspaceState();
}

class _PublicListingWorkspaceState extends State<PublicListingWorkspace> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String? _statusMessage;

  Map<String, dynamic> _settings = const {};
  bool _publicListingEnabled = false;
  bool _showPricing = false;
  bool _trialAvailable = false;
  bool _contactVisible = false;

  bool _initialPublicListing = false;
  bool _initialShowPricing = false;
  bool _initialTrialAvailable = false;
  bool _initialContactVisible = false;

  bool get _canEdit =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasAnyPermission(const [
        'gym.profile.manage',
        'gym.manage',
        'manage_settings',
      ]);

  bool get _hasChanges =>
      _publicListingEnabled != _initialPublicListing ||
      _showPricing != _initialShowPricing ||
      _trialAvailable != _initialTrialAvailable ||
      _contactVisible != _initialContactVisible;

  int get _enabledControlsCount =>
      (_publicListingEnabled ? 1 : 0) +
      (_showPricing ? 1 : 0) +
      (_trialAvailable ? 1 : 0) +
      (_contactVisible ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool preserveBanner = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      if (!preserveBanner) _statusMessage = null;
    });
    try {
      final settings = await widget.repository.fetchGymPublicListingSettings();
      if (!mounted) return;
      final publicOn = settings['public_listing_enabled'] == true;
      final pricingOn =
          settings['show_pricing'] == true ||
          settings['pricing_visible'] == true;
      final trialOn = settings['trial_available'] == true;
      final contactOn = settings['contact_visible'] == true;

      setState(() {
        _settings = settings;
        _publicListingEnabled = publicOn;
        _showPricing = pricingOn;
        _trialAvailable = trialOn;
        _contactVisible = contactOn;
        _initialPublicListing = publicOn;
        _initialShowPricing = pricingOn;
        _initialTrialAvailable = trialOn;
        _initialContactVisible = contactOn;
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

  void _resetChanges() {
    setState(() {
      _publicListingEnabled = _initialPublicListing;
      _showPricing = _initialShowPricing;
      _trialAvailable = _initialTrialAvailable;
      _contactVisible = _initialContactVisible;
    });
  }

  Future<void> _save() async {
    if (!_canEdit || _saving) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      final response = await widget.repository.updateGymPublicListingSettings({
        'public_listing_enabled': _publicListingEnabled,
        'show_pricing': _showPricing,
        'pricing_visible': _showPricing,
        'trial_available': _trialAvailable,
        'contact_visible': _contactVisible,
      });
      if (!mounted) return;
      final serverMessage = _lText(response['message']) ??
          'Public listing settings updated.';
      setState(() => _statusMessage = serverMessage);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(serverMessage)));
      await _load(preserveBanner: true);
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

  Future<void> _copyPublicUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Public listing link copied.')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading && _settings.isEmpty;
    final approval =
        (_lText(_settings['public_listing_approval_status']) ??
                _lText(_settings['approval_status']) ??
                'pending')
            .toLowerCase();
    final isApproved = approval == 'approved';
    final slug = _lText(_settings['slug']);
    final logoUrl = _lText(_settings['logo_url']);
    final gymName = _lText(_settings['name']) ?? 'Gym Listing';
    final city = _lText(_settings['city']) ?? 'City not set';
    final contactNumber = _lText(_settings['contact_number']);
    final theme = Theme.of(context).textTheme;

    final showSubOptionHint =
        !_publicListingEnabled &&
        (_showPricing || _trialAvailable || _contactVisible);
    final showMissingContactWarning =
        _contactVisible && contactNumber == null;

    return SafeArea(
      top: false,
      child: AsyncStateView(
        isLoading: waiting,
        error: _error,
        onRetry: () => _load(),
        loadingChild: const LoadingState(
          label: 'Loading public listing settings...',
        ),
        child: RefreshIndicator(
          onRefresh: () => _load(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    TeamRosterSummary(
                      metrics: {
                        'Approval': _lLabel(approval),
                        'Visibility': _publicListingEnabled
                            ? 'Public'
                            : 'Private',
                        'Controls on': '$_enabledControlsCount / 4',
                      },
                    ),
                    const Divider(height: 1, color: AppColors.stroke),
                    if (!isApproved)
                      _CalloutBanner(
                        icon: Icons.info_outline_rounded,
                        color: AppColors.warning,
                        text:
                            'Public listing approval status is "$approval". Changes saved here take effect on public discovery once platform approval is granted.',
                      )
                    else if (_publicListingEnabled)
                      const _CalloutBanner(
                        icon: Icons.verified_rounded,
                        color: AppColors.success,
                        text:
                            'Live on Gym Atlas Discovery. Members and visitors can view your public page.',
                      ),
                    if (_statusMessage != null)
                      StatusBadge(
                        label: _statusMessage!,
                        color: AppColors.success,
                        icon: Icons.check_circle_rounded,
                      ),
                    MemberSheetPanel(
                      title: 'Live discovery preview',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 12,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 24,
                                backgroundColor: AppColors.primary.withValues(
                                  alpha: 0.12,
                                ),
                                backgroundImage: logoUrl != null
                                    ? NetworkImage(logoUrl)
                                    : null,
                                child: logoUrl != null
                                    ? null
                                    : const Icon(
                                        Icons.public_rounded,
                                        color: AppColors.primary,
                                      ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  spacing: 3,
                                  children: [
                                    Text(gymName, style: theme.titleMedium),
                                    Text(city, style: theme.bodySmall),
                                  ],
                                ),
                              ),
                              StatusBadge(
                                label: _publicListingEnabled && isApproved
                                    ? 'Live'
                                    : 'Hidden',
                                color: _publicListingEnabled && isApproved
                                    ? AppColors.success
                                    : AppColors.textMuted,
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              _PreviewChip(
                                icon: Icons.sell_outlined,
                                label: _showPricing
                                    ? 'Pricing visible'
                                    : 'Pricing hidden',
                                active: _showPricing,
                              ),
                              _PreviewChip(
                                icon: Icons.flag_outlined,
                                label: _trialAvailable
                                    ? 'Trial CTA on'
                                    : 'No trial CTA',
                                active: _trialAvailable,
                              ),
                              _PreviewChip(
                                icon: Icons.call_outlined,
                                label: _contactVisible
                                    ? 'Contact shown'
                                    : 'Contact hidden',
                                active: _contactVisible,
                              ),
                            ],
                          ),
                          if (slug != null)
                            Container(
                              padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSoft,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.stroke),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.link_rounded,
                                    size: 16,
                                    color: AppColors.primary,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'https://gymatlas.in/gyms/$slug',
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.bodySmall?.copyWith(
                                        color: AppColors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Copy public link',
                                    onPressed: () => _copyPublicUrl(
                                      'https://gymatlas.in/gyms/$slug',
                                    ),
                                    icon: const Icon(Icons.copy_rounded, size: 16),
                                  ),
                                ],
                              ),
                            ),
                          if (widget.onOpenSection != null)
                            Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                onPressed: () =>
                                    widget.onOpenSection!('Gym Profile'),
                                icon: const Icon(
                                  Icons.storefront_outlined,
                                  size: 18,
                                ),
                                label: const Text('Edit Gym Profile'),
                              ),
                            ),
                        ],
                      ),
                    ),
                    MemberSheetPanel(
                      title: 'Visibility controls',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _ToggleControlRow(
                            icon: Icons.public_rounded,
                            title: 'Public listing enabled',
                            subtitle:
                                'Allow this gym to appear in Gym Atlas discovery pages.',
                            value: _publicListingEnabled,
                            onChanged: _canEdit && !_saving
                                ? (v) =>
                                      setState(() => _publicListingEnabled = v)
                                : null,
                          ),
                          const Divider(height: 1, color: AppColors.stroke),
                          _ToggleControlRow(
                            icon: Icons.sell_rounded,
                            title: 'Show pricing',
                            subtitle:
                                'Display membership pricing tiers on public detail pages.',
                            value: _showPricing,
                            onChanged: _canEdit && !_saving
                                ? (v) => setState(() => _showPricing = v)
                                : null,
                          ),
                          const Divider(height: 1, color: AppColors.stroke),
                          _ToggleControlRow(
                            icon: Icons.flag_rounded,
                            title: 'Trial available',
                            subtitle:
                                'Show a trial booking CTA so visitors can request a session.',
                            value: _trialAvailable,
                            onChanged: _canEdit && !_saving
                                ? (v) => setState(() => _trialAvailable = v)
                                : null,
                          ),
                          const Divider(height: 1, color: AppColors.stroke),
                          _ToggleControlRow(
                            icon: Icons.call_rounded,
                            title: 'Contact visible',
                            subtitle:
                                'Expose the gym phone number alongside public CTAs.',
                            value: _contactVisible,
                            onChanged: _canEdit && !_saving
                                ? (v) => setState(() => _contactVisible = v)
                                : null,
                          ),
                          if (showSubOptionHint) ...[
                            const SizedBox(height: 10),
                            const _CalloutBanner(
                              icon: Icons.visibility_off_outlined,
                              color: AppColors.info,
                              text:
                                  'Sub-options apply once Public listing is enabled.',
                            ),
                          ],
                          if (showMissingContactWarning) ...[
                            const SizedBox(height: 10),
                            const _CalloutBanner(
                              icon: Icons.warning_amber_rounded,
                              color: AppColors.warning,
                              text:
                                  'Contact visible is enabled, but no contact number is set in Gym Profile yet.',
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (_canEdit)
                      Row(
                        children: [
                          if (_hasChanges) ...[
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                ),
                                onPressed: _saving ? null : _resetChanges,
                                child: const Text('Reset'),
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Expanded(
                            flex: 2,
                            child: GradientButton(
                              label: _saving
                                  ? 'Saving...'
                                  : 'Save listing settings',
                              icon: Icons.save_rounded,
                              loading: _saving,
                              expanded: true,
                              onPressed:
                                  _saving || !_hasChanges ? null : _save,
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CalloutBanner extends StatelessWidget {
  const _CalloutBanner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  const _PreviewChip({
    required this.icon,
    required this.label,
    required this.active,
  });

  final IconData icon;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? AppColors.success : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active
            ? AppColors.success.withValues(alpha: 0.10)
            : AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active
              ? AppColors.success.withValues(alpha: 0.30)
              : AppColors.stroke,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ToggleControlRow extends StatelessWidget {
  const _ToggleControlRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: SwitchListTile.adaptive(
        contentPadding: const EdgeInsets.symmetric(vertical: 4),
        secondary: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: (value ? AppColors.success : AppColors.surfaceMuted)
                .withValues(alpha: value ? 0.14 : 1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            icon,
            size: 18,
            color: value ? AppColors.success : AppColors.textMuted,
          ),
        ),
        title: Text(title, style: Theme.of(context).textTheme.titleSmall),
        subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}

String? _lText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _lLabel(Object? value) {
  final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}
