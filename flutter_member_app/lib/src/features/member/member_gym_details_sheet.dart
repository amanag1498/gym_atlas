import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/common_widgets.dart';
import '../../../core/widgets/error_state.dart';
import '../../../core/widgets/loading_state.dart';
import '../../../core/widgets/premium_card.dart';
import '../../core/user_facing_error.dart';
import 'discovery_media.dart';
import 'member_repository.dart';
import 'widgets/gym_status_widgets.dart';

Future<void> showMemberGymDetailsSheet(
  BuildContext context, {
  required MemberRepository repository,
  Map<String, dynamic>? initialRelationship,
  Map<String, dynamic>? initialData,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      return DraggableScrollableSheet(
        initialChildSize: 0.84,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scrollController) {
          return _MemberGymDetailsSheetBody(
            repository: repository,
            scrollController: scrollController,
            initialRelationship: initialRelationship,
            initialData: initialData,
          );
        },
      );
    },
  );
}

class _MemberGymDetailsSheetBody extends StatefulWidget {
  const _MemberGymDetailsSheetBody({
    required this.repository,
    required this.scrollController,
    this.initialRelationship,
    this.initialData,
  });

  final MemberRepository repository;
  final ScrollController scrollController;
  final Map<String, dynamic>? initialRelationship;
  final Map<String, dynamic>? initialData;

  @override
  State<_MemberGymDetailsSheetBody> createState() =>
      _MemberGymDetailsSheetBodyState();
}

class _MemberGymDetailsSheetBodyState
    extends State<_MemberGymDetailsSheetBody> {
  late bool _loading;
  String? _error;
  late Map<String, dynamic> _data;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialData;
    if (initial != null && initial.isNotEmpty) {
      _data = Map<String, dynamic>.from(initial);
      _loading = false;
    } else {
      _data = const <String, dynamic>{};
      _loading = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.repository.fetchMyGym();
      final payload = response['data'];
      if (!mounted) return;
      setState(() {
        _data = payload is Map
            ? Map<String, dynamic>.from(payload)
            : const <String, dynamic>{};
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> _map(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : const {};

  List<Map<String, dynamic>> _mapList(Object? value) =>
      (value as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  String? _text(Object? value) {
    final s = value?.toString().trim() ?? '';
    return s.isEmpty ? null : s;
  }

  double? _doubleVal(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }

  String _fullAddress(
    Map<String, dynamic> primary,
    Map<String, dynamic> fallback,
  ) {
    final parts = <String>[
      for (final key in const ['address_line', 'city', 'state', 'pincode'])
        if ((_text(primary[key]) ?? _text(fallback[key])) case final val?) val,
    ];
    return parts.join(', ');
  }

  Future<void> _callGym(String phone) async {
    final sanitized = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final uri = Uri(scheme: 'tel', path: sanitized.isEmpty ? phone : sanitized);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not start a phone call.')),
      );
    }
  }

  Future<void> _openMaps(
    Map<String, dynamic> branch,
    Map<String, dynamic> gym,
  ) async {
    final lat = _doubleVal(branch['latitude']) ?? _doubleVal(gym['latitude']);
    final lng = _doubleVal(branch['longitude']) ?? _doubleVal(gym['longitude']);
    final address = _fullAddress(branch, gym);
    final query = (lat != null && lng != null)
        ? '$lat,$lng'
        : address.isNotEmpty
        ? address
        : null;
    if (query == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Location details are unavailable.')),
      );
      return;
    }
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': query,
    });
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open maps on this device.')),
      );
    }
  }

  Future<void> _openInstagram(String handle) async {
    final normalized = handle.startsWith('http')
        ? handle
        : 'https://instagram.com/${handle.replaceFirst('@', '')}';
    final uri = Uri.tryParse(normalized);
    if (uri == null) return;
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Instagram link.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final relGym = _map(widget.initialRelationship?['gym']);
    final relBranch = _map(widget.initialRelationship?['branch']);
    final gym = _map(_data['gym']).isNotEmpty ? _map(_data['gym']) : relGym;
    final branch = _map(_data['active_branch']).isNotEmpty
        ? _map(_data['active_branch'])
        : relBranch;
    final status = _map(_data['operating_status']).isNotEmpty
        ? _map(_data['operating_status'])
        : _map(widget.initialRelationship?['operating_status']);
    final occupancy = _map(_data['live_occupancy']).isNotEmpty
        ? _map(_data['live_occupancy'])
        : _map(widget.initialRelationship?['live_occupancy']);
    final weeklySchedule = _mapList(_data['weekly_schedule']);
    final closures = _mapList(_data['upcoming_closures']);
    final branches = _mapList(_data['branches']);
    final trainers = _mapList(_data['trainers']);
    final facilities = _mapList(gym['facilities']);
    final heroImage = gymDiscoveryHeroImage(gym);
    final logoUrl = _text(gym['logo_url']);
    final gymName = _text(gym['name']) ?? 'My Gym';
    final branchParts = <String>[
      if (_text(branch['name']) case final name?) name,
      if (_text(branch['city']) case final city?) city,
    ];
    final branchLabel = branchParts.isEmpty ? null : branchParts.join(' · ');
    final contactNumber = _text(gym['contact_number']);
    final instagram = _text(gym['instagram_profile']);
    final address = _fullAddress(branch, gym);
    final count = (occupancy['members_in_gym_count'] as num?)?.toInt() ?? 0;
    final busynessLevel = occupancy['busyness_level']?.toString() ?? 'quiet';
    final busynessLabel = _text(occupancy['busyness_label']) ?? 'Quiet';
    final todayHours = _text(status['today_hours_label']);

    return Material(
      color: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.stroke,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              12,
              AppSpacing.sm,
              10,
            ),
            child: Row(
              children: [
                if (logoUrl != null) ...[
                  AppNetworkImage(
                    imageUrl: logoUrl,
                    width: 40,
                    height: 40,
                    borderRadius: 12,
                    fit: BoxFit.cover,
                    placeholderIcon: Icons.fitness_center_rounded,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        gymName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      if (branchLabel != null)
                        Text(
                          branchLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: AppColors.textSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Refresh gym details',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppColors.textPrimary,
                  ),
                ),
                IconButton(
                  tooltip: 'Close gym details',
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.stroke),
          Expanded(
            child: (_loading && _data.isEmpty)
                ? const LoadingState(label: 'Loading gym details...')
                : (_error != null && _data.isEmpty)
                ? SingleChildScrollView(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: ErrorState(message: _error!, onRetry: _load),
                  )
                : ListView(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.xl,
                    ),
                    children: [
                      if (heroImage != null ||
                          gym['is_verified'] == true ||
                          gym['women_only'] == true ||
                          gym['women_friendly'] == true) ...[
                        _buildBannerCard(
                          context,
                          heroImage: heroImage,
                          gym: gym,
                        ),
                        const SizedBox(height: 14),
                      ],
                      _buildLiveStatusCard(
                        context,
                        status: status,
                        todayHours: todayHours,
                        occupancy: occupancy,
                        count: count,
                        busynessLevel: busynessLevel,
                        busynessLabel: busynessLabel,
                      ),
                      if (closures.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildClosuresCard(context, closures),
                      ],
                      if (contactNumber != null ||
                          address.isNotEmpty ||
                          instagram != null) ...[
                        const SizedBox(height: 14),
                        _buildQuickActions(
                          context,
                          phone: contactNumber,
                          instagram: instagram,
                          branch: branch,
                          gym: gym,
                        ),
                      ],
                      if (weeklySchedule.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildWeeklyScheduleCard(context, weeklySchedule),
                      ],
                      if (address.isNotEmpty ||
                          facilities.isNotEmpty ||
                          _text(gym['description']) != null) ...[
                        const SizedBox(height: 14),
                        _buildLocationAndFacilitiesCard(
                          context,
                          address: address,
                          description: _text(gym['description']),
                          facilities: facilities,
                        ),
                      ],
                      if (trainers.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _buildTrainersCard(context, trainers),
                      ],
                      if (branches.length > 1) ...[
                        const SizedBox(height: 14),
                        _buildOtherBranchesCard(context, branches),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildBannerCard(
    BuildContext context, {
    required String? heroImage,
    required Map<String, dynamic> gym,
  }) {
    final hasBadges =
        gym['is_verified'] == true ||
        gym['women_only'] == true ||
        gym['women_friendly'] == true;
    return PremiumCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heroImage != null)
            AppNetworkImage(
              imageUrl: heroImage,
              height: 140,
              borderRadius: 0,
              fit: BoxFit.cover,
              placeholderIcon: Icons.storefront_rounded,
            ),
          if (hasBadges)
            Padding(
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (gym['is_verified'] == true)
                    const StatusBadge(
                      label: 'Verified',
                      color: AppColors.info,
                      icon: Icons.verified_rounded,
                    ),
                  if (gym['women_only'] == true)
                    const StatusBadge(
                      label: 'Women-only',
                      color: AppColors.accentPurple,
                    )
                  else if (gym['women_friendly'] == true)
                    const StatusBadge(
                      label: 'Women-friendly',
                      color: AppColors.accentPurple,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildLiveStatusCard(
    BuildContext context, {
    required Map<String, dynamic> status,
    required String? todayHours,
    required Map<String, dynamic> occupancy,
    required int count,
    required String busynessLevel,
    required String busynessLabel,
  }) {
    final theme = Theme.of(context).textTheme;
    final busynessColor = gymBusynessColor(busynessLevel);
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final state = status['state']?.toString().toLowerCase() ?? '';
    final showTodayHours =
        todayHours != null &&
        state != 'holiday' &&
        state != 'weekly_off' &&
        state != 'unconfigured';

    final badge = StatusBadge(label: busynessLabel, color: busynessColor);

    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Live gym status', style: theme.titleMedium),
          if (status.isNotEmpty) GymOpeningStatusPill(operatingStatus: status),
          if (showTodayHours)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Today: $todayHours',
                    style: theme.bodySmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          if (occupancy.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.stroke),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: busynessColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.groups_2_rounded,
                          size: 20,
                          color: busynessColor,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              '$count ${count == 1 ? 'member' : 'members'} in gym now',
                              style: theme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              'Based on active check-ins right now',
                              style: theme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      if (!largeText) ...[
                        const SizedBox(width: 8),
                        badge,
                      ],
                    ],
                  ),
                  if (largeText) badge,
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildClosuresCard(
    BuildContext context,
    List<Map<String, dynamic>> closures,
  ) {
    final theme = Theme.of(context).textTheme;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('Upcoming holidays & closures', style: theme.titleMedium),
          for (final closure in closures) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.28),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.event_busy_rounded,
                    size: 18,
                    color: AppColors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text(
                          _formatClosureDate(closure['closed_on']),
                          style: theme.titleSmall,
                        ),
                        Text(
                          _text(closure['reason']) ?? 'Scheduled closure',
                          style: theme.bodySmall,
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_closureRelativeTag(closure) case final tag?)
                              StatusBadge(
                                label: tag,
                                color: AppColors.error,
                              ),
                            StatusBadge(
                              label: closure['scope'] == 'branch'
                                  ? 'Branch only'
                                  : 'All branches',
                              color: AppColors.warning,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String? _closureRelativeTag(Map<String, dynamic> closure) {
    final daysAway = (closure['days_away'] as num?)?.toInt();
    if (closure['is_today'] == true || daysAway == 0) return 'Today';
    if (daysAway == 1) return 'Tomorrow';
    if (daysAway != null && daysAway > 1) return 'In $daysAway days';
    return null;
  }

  Widget _buildQuickActions(
    BuildContext context, {
    required String? phone,
    required String? instagram,
    required Map<String, dynamic> branch,
    required Map<String, dynamic> gym,
  }) {
    final address = _fullAddress(branch, gym);
    final hasMap =
        (_doubleVal(branch['latitude']) ?? _doubleVal(gym['latitude'])) !=
            null ||
        address.isNotEmpty;

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        if (phone != null)
          OutlinedButton.icon(
            onPressed: () => _callGym(phone),
            icon: const Icon(Icons.call_outlined, size: 18),
            label: const Text('Call gym'),
          ),
        if (hasMap)
          OutlinedButton.icon(
            onPressed: () => _openMaps(branch, gym),
            icon: const Icon(Icons.directions_outlined, size: 18),
            label: const Text('Directions'),
          ),
        if (instagram != null)
          OutlinedButton.icon(
            onPressed: () => _openInstagram(instagram),
            icon: const Icon(Icons.alternate_email_rounded, size: 18),
            label: const Text('Instagram'),
          ),
      ],
    );
  }

  Widget _buildWeeklyScheduleCard(
    BuildContext context,
    List<Map<String, dynamic>> schedule,
  ) {
    final theme = Theme.of(context).textTheme;
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Text('Weekly hours', style: theme.titleMedium),
          for (var i = 0; i < schedule.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: largeText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        _ScheduleDayHeading(item: schedule[i]),
                        Text(
                          schedule[i]['formatted']?.toString() ?? 'Closed',
                          style: theme.bodySmall?.copyWith(
                            color: schedule[i]['is_weekly_off'] == true
                                ? AppColors.textMuted
                                : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 2,
                          child: _ScheduleDayHeading(item: schedule[i]),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 3,
                          child: Text(
                            schedule[i]['formatted']?.toString() ?? 'Closed',
                            textAlign: TextAlign.right,
                            style: theme.bodySmall?.copyWith(
                              color: schedule[i]['is_weekly_off'] == true
                                  ? AppColors.textMuted
                                  : AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLocationAndFacilitiesCard(
    BuildContext context, {
    required String address,
    required String? description,
    required List<Map<String, dynamic>> facilities,
  }) {
    final theme = Theme.of(context).textTheme;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text('Location & facilities', style: theme.titleMedium),
          if (address.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(address, style: theme.bodyMedium)),
              ],
            ),
          if (description != null) Text(description, style: theme.bodySmall),
          if (facilities.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final facility in facilities)
                  if (_text(facility['name']) case final name?)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Text(
                        name,
                        style: theme.labelMedium?.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTrainersCard(
    BuildContext context,
    List<Map<String, dynamic>> trainers,
  ) {
    final theme = Theme.of(context).textTheme;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('Trainers (${trainers.length})', style: theme.titleMedium),
          for (final trainer in trainers)
            Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: const Icon(
                    Icons.fitness_center_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        _text(trainer['name']) ?? 'Coach',
                        style: theme.titleSmall,
                      ),
                      if (_text(trainer['primary_specialization']) ??
                              _text(trainer['experience_label'])
                          case final sub?)
                        Text(sub, style: theme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildOtherBranchesCard(
    BuildContext context,
    List<Map<String, dynamic>> branches,
  ) {
    final theme = Theme.of(context).textTheme;
    return PremiumCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Text('Branches (${branches.length})', style: theme.titleMedium),
          for (final b in branches)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.stroke),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _text(b['name']) ?? 'Branch',
                          style: theme.titleSmall,
                        ),
                      ),
                      if (b['is_selected'] == true)
                        const StatusBadge(
                          label: 'Your branch',
                          color: AppColors.primary,
                        ),
                    ],
                  ),
                  if (_map(b['operating_status']).isNotEmpty)
                    GymOpeningStatusPill(
                      operatingStatus: _map(b['operating_status']),
                      compact: true,
                    ),
                  if (_map(b['live_occupancy']).isNotEmpty)
                    LiveGymCrowdPill(
                      liveOccupancy: _map(b['live_occupancy']),
                      compact: true,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String _formatClosureDate(Object? raw) {
    final s = _text(raw);
    if (s == null) return 'Upcoming date';
    final parsed = tryParseIndiaDate(s);
    if (parsed == null) return s;
    return DateFormat('EEE, d MMM yyyy').format(parsed);
  }
}

class _ScheduleDayHeading extends StatelessWidget {
  const _ScheduleDayHeading({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final isToday = item['is_today'] == true;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          item['label']?.toString() ?? '',
          style: theme.titleSmall?.copyWith(
            color: isToday ? AppColors.primary : AppColors.textPrimary,
            fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        if (isToday)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              'Today',
              style: theme.labelSmall?.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
      ],
    );
  }
}
