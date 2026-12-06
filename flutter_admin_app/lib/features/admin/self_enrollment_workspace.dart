import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';

class SelfEnrollmentWorkspace extends StatefulWidget {
  const SelfEnrollmentWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<SelfEnrollmentWorkspace> createState() =>
      _SelfEnrollmentWorkspaceState();
}

class _SelfEnrollmentWorkspaceState extends State<SelfEnrollmentWorkspace> {
  int? _branchId;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _load();
  }

  int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  List<Map<String, dynamic>> get _branches {
    final seen = <int>{};
    final items = <Map<String, dynamic>>[];
    final activeGymId = widget.repository.activeGymId;

    void addBranch(Map<dynamic, dynamic> raw, {Object? fallbackGymId}) {
      final map = Map<String, dynamic>.from(raw);
      map['gym_id'] ??= fallbackGymId;
      final gymId = _asInt(map['gym_id']);
      if (activeGymId != null && gymId != null && gymId != activeGymId) return;
      final id = _asInt(map['id']);
      if (id != null && seen.add(id)) {
        items.add(map);
      }
    }

    for (final gym in widget.appUser.gyms) {
      for (final raw in gym['branches'] as List<dynamic>? ?? const []) {
        if (raw is Map) addBranch(raw, fallbackGymId: gym['id']);
      }
    }
    for (final branch in widget.appUser.branches) {
      addBranch(branch);
    }
    for (final raw in _data['branches'] as List<dynamic>? ?? const []) {
      if (raw is Map) addBranch(raw);
    }
    return items;
  }

  List<Map<String, dynamic>> get _links {
    final direct = _data['links'];
    if (direct is List) {
      return direct.whereType<Map>().map(Map<String, dynamic>.from).toList();
    }
    final combined = <Map<String, dynamic>>[];
    if (_data['gym_link'] is Map) {
      combined.add(Map<String, dynamic>.from(_data['gym_link'] as Map));
    }
    for (final item in _data['branch_links'] as List<dynamic>? ?? const []) {
      if (item is Map) combined.add(Map<String, dynamic>.from(item));
    }
    return combined;
  }

  List<Map<String, dynamic>> get _submissions =>
      ((_data['submissions'] ?? _data['recent_submissions'])
                  as List<dynamic>? ??
              const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.repository.fetchSelfEnrollment(
        branchId: _branchId,
      );
      if (!mounted) return;
      setState(() => _data = response);
    } catch (error) {
      if (mounted) setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runAction(
    Future<void> Function() action, {
    String? message,
    bool reload = true,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      if (message != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
      if (reload) await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLink(String url) async {
    if (url.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Self-enrollment link copied to clipboard.')),
    );
  }

  Future<void> _shareQr(int id, {required bool poster}) async {
    await _runAction(() async {
      final bytes = await widget.repository.fetchSelfEnrollmentQrSvgBytes(
        id,
        download: poster,
      );
      await shareAdminExport(
        bytes: bytes,
        fileName: poster
            ? 'gym-enrollment-$id-poster.svg'
            : 'gym-enrollment-$id.svg',
        mimeType: 'image/svg+xml',
      );
    }, reload: false);
  }

  Future<void> _toggleLink(int id, bool currentlyActive) async {
    if (currentlyActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => const ConfirmationDialog(
          title: 'Disable enrollment link?',
          message:
              'Walk-in members scanning this QR poster or opening its link will not be able to self-enroll until it is re-enabled.',
          confirmLabel: 'Disable Link',
        ),
      );
      if (confirmed != true) return;
    }
    await _runAction(
      () => widget.repository.toggleSelfEnrollmentLink(id),
      message: currentlyActive
          ? 'Enrollment link disabled.'
          : 'Enrollment link enabled.',
    );
  }

  Future<void> _rotateLink(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Rotate enrollment link?',
        message:
            'Old printed QR codes and previously shared URLs for this link will immediately stop working.',
        confirmLabel: 'Rotate Link',
      ),
    );
    if (confirmed != true) return;
    await _runAction(
      () => widget.repository.rotateSelfEnrollmentLink(id),
      message: 'Enrollment link rotated. Reprint any desk QR posters.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final branches = _branches;
    final selectedBranch =
        _branchId == null || branches.any((b) => _asInt(b['id']) == _branchId)
        ? _branchId
        : null;
    final links = _links;
    final submissions = _submissions;

    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(
        label: 'Loading self-enrollment QR links and submissions...',
      ),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          children: [
            PremiumCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Member Self-Enrollment & QR Desk',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Share front-desk QR posters or links so walk-ins can register directly into your gym or branch.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh',
                        onPressed: _busy ? null : _load,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  if (branches.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.md),
                    SizedBox(
                      width: 260,
                      child: DropdownButtonFormField<int?>(
                        initialValue: selectedBranch,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Filter by branch',
                          isDense: true,
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All branches'),
                          ),
                          ...branches.map(
                            (branch) => DropdownMenuItem<int?>(
                              value: _asInt(branch['id']),
                              child: Text(
                                branch['name']?.toString() ?? 'Branch',
                              ),
                            ),
                          ),
                        ],
                        onChanged: _busy
                            ? null
                            : (value) {
                                setState(() => _branchId = value);
                                _load();
                              },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Enrollment QR Links (${links.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (links.isEmpty)
              const EmptyState(
                title: 'No enrollment links available',
                message:
                    'Enrollment QR links for your gym and branches will appear here.',
                icon: Icons.qr_code_2_rounded,
              )
            else
              ...links.map((link) => _buildLinkCard(context, link)),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Recent Self-Enrollment Submissions (${submissions.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppSpacing.sm),
            if (submissions.isEmpty)
              const EmptyState(
                title: 'No self-enrollment submissions yet',
                message:
                    'Members who register using your QR posters or public links will show up here.',
                icon: Icons.how_to_reg_rounded,
              )
            else
              ...submissions.map(
                (submission) => _buildSubmissionCard(context, submission),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkCard(BuildContext context, Map<String, dynamic> link) {
    final id = _asInt(link['id']);
    final branchMap = link['branch'] as Map?;
    final branchName =
        link['branch_name']?.toString() ?? branchMap?['name']?.toString();
    final title =
        link['name']?.toString() ??
        link['label']?.toString() ??
        (branchName != null
            ? '$branchName Enrollment'
            : 'Gym-wide Enrollment Link');
    final isActive =
        link['is_active'] == true ||
        link['enabled'] == true ||
        link['status']?.toString().toLowerCase() == 'active';
    final submissionsCount =
        _asInt(
          link['submissions_count'] ??
              link['enrollments_count'] ??
              link['uses_count'],
        ) ??
        0;
    final publicUrl =
        (link['public_url'] ?? link['url'] ?? link['enrollment_url'] ?? '')
            .toString();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: PremiumCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(
                    Icons.qr_code_scanner_rounded,
                    color: AppColors.primaryBright,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${branchName ?? 'Gym-wide (All branches)'} · $submissionsCount submission${submissionsCount == 1 ? '' : 's'}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                StatusBadge(label: isActive ? 'Active' : 'Disabled'),
              ],
            ),
            if (publicUrl.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: SelectableText(
                  publicUrl,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                OutlinedButton.icon(
                  onPressed: publicUrl.isEmpty
                      ? null
                      : () => _copyLink(publicUrl),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy Link'),
                ),
                if (id != null) ...[
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _shareQr(id, poster: false),
                    icon: const Icon(Icons.qr_code_rounded, size: 18),
                    label: const Text('Share QR'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _shareQr(id, poster: true),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: const Text('Share Poster'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _toggleLink(id, isActive),
                    icon: Icon(
                      isActive
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                      size: 18,
                    ),
                    label: Text(isActive ? 'Disable' : 'Enable'),
                  ),
                  TextButton.icon(
                    onPressed: _busy ? null : () => _rotateLink(id),
                    icon: const Icon(Icons.autorenew_rounded, size: 18),
                    label: const Text('Rotate Link'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String? _nonEmptyText(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  Widget _buildSubmissionCard(
    BuildContext context,
    Map<String, dynamic> submission,
  ) {
    final userMap =
        submission['user'] as Map? ?? submission['member'] as Map?;
    final branchMap = submission['branch'] as Map?;
    final name =
        _nonEmptyText(submission['submitted_name']) ??
        _nonEmptyText(userMap?['name']) ??
        _nonEmptyText(submission['member_name']) ??
        _nonEmptyText(submission['name']) ??
        'Member';
    final email =
        _nonEmptyText(submission['submitted_email']) ??
        _nonEmptyText(userMap?['email']) ??
        _nonEmptyText(submission['email']) ??
        '';
    final phone =
        _nonEmptyText(submission['submitted_phone']) ??
        _nonEmptyText(userMap?['phone']) ??
        _nonEmptyText(submission['phone']) ??
        '';
    final branch =
        _nonEmptyText(submission['branch_name']) ??
        _nonEmptyText(branchMap?['name']) ??
        'Gym-wide';
    final status =
        _nonEmptyText(submission['outcome']) ??
        _nonEmptyText(submission['status']) ??
        'completed';
    final submittedAt = prettyDateTime(
      submission['submitted_at'] ?? submission['created_at'],
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: PremiumCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (email.trim().isNotEmpty) email.trim(),
                      if (phone.trim().isNotEmpty) phone.trim(),
                      branch,
                    ].join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Submitted $submittedAt',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            StatusBadge(label: status),
          ],
        ),
      ),
    );
  }
}
