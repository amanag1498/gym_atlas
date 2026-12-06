import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'self_enrollment_qr_renderer.dart';

enum _EnrollmentTab { links, submissions }

enum _EnrollmentLinkAction {
  displayQr,
  displayPoster,
  copy,
  shareQr,
  sharePoster,
  toggle,
  rotate,
}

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
  _EnrollmentTab _selectedTab = _EnrollmentTab.links;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _actionMessage;
  bool _actionIsError = false;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  int? _asInt(Object? value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  static String? _nonEmptyText(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static bool _isLinkActive(Map<String, dynamic> link) =>
      link['is_active'] == true ||
      link['enabled'] == true ||
      link['status']?.toString().toLowerCase() == 'active';

  static String _linkPublicUrl(Map<String, dynamic> link) =>
      (link['public_url'] ?? link['url'] ?? link['enrollment_url'] ?? '')
          .toString()
          .trim();

  static String? _linkBranchName(Map<String, dynamic> link) {
    final branchMap = link['branch'] as Map?;
    return _nonEmptyText(link['branch_name']) ??
        _nonEmptyText(branchMap?['name']);
  }

  static String _linkTitle(Map<String, dynamic> link, String? branchName) =>
      _nonEmptyText(link['name']) ??
      _nonEmptyText(link['label']) ??
      (branchName != null
          ? '$branchName Enrollment'
          : 'Gym-wide Enrollment Link');

  String _activeGymLabel() {
    final activeGymId = widget.repository.activeGymId;
    for (final gym in widget.appUser.gyms) {
      if (activeGymId == null || _asInt(gym['id']) == activeGymId) {
        final name = _nonEmptyText(gym['name']);
        if (name != null) return name;
      }
    }
    return 'GymAtlas';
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

  Map<String, dynamic>? get _primaryLink {
    final links = _links;
    if (links.isEmpty) return null;
    for (final link in links) {
      if (_isLinkActive(link) && _asInt(link['id']) != null) {
        return link;
      }
    }
    return links.first;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.repository.fetchSelfEnrollment(
        branchId: widget.repository.activeBranchId,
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
    setState(() {
      _busy = true;
      _actionMessage = null;
      _actionIsError = false;
    });
    try {
      await action();
      if (!mounted) return;
      if (message != null) {
        setState(() {
          _actionMessage = message;
          _actionIsError = false;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
      if (reload) await _load();
    } catch (error) {
      if (mounted) {
        final msg = userFacingError(error);
        setState(() {
          _actionMessage = msg;
          _actionIsError = true;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(msg)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyLink(String url) async {
    if (url.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    const msg = 'Self-enrollment link copied to clipboard.';
    setState(() {
      _actionMessage = msg;
      _actionIsError = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(msg)));
  }

  Future<Uint8List?> _tryFetchSvg(int id, {required bool poster}) async {
    try {
      final bytes = await widget.repository.fetchSelfEnrollmentQrSvgBytes(
        id,
        download: poster,
      );
      if (looksLikeSvgBytes(bytes)) return bytes;
    } catch (_) {
      // Fallback handled below.
    }
    if (poster) {
      try {
        final codeBytes = await widget.repository.fetchSelfEnrollmentQrSvgBytes(
          id,
          download: false,
        );
        if (looksLikeSvgBytes(codeBytes)) return codeBytes;
      } catch (_) {
        // Fallback handled below.
      }
    }
    return null;
  }

  Future<void> _shareQr(
    Map<String, dynamic> link, {
    required bool poster,
  }) async {
    final id = _asInt(link['id']);
    final publicUrl = _linkPublicUrl(link);
    final branchName = _linkBranchName(link);
    final linkTitle = _linkTitle(link, branchName);
    final gymName = _activeGymLabel();

    if (id == null) {
      if (publicUrl.isNotEmpty) {
        await shareAdminText(
          text: 'Join $gymName using this enrollment link: $publicUrl',
          subject: '$gymName Enrollment',
          context: context,
        );
      }
      return;
    }

    await _runAction(() async {
      final svgBytes = await _tryFetchSvg(id, poster: poster);
      if (!mounted) return;

      if (svgBytes != null) {
        Uint8List? pngBytes;
        try {
          pngBytes = await renderSelfEnrollmentQrPng(
            svgBytes: svgBytes,
            poster: poster,
            title: gymName,
            subtitle: branchName ?? linkTitle,
          );
        } catch (_) {
          pngBytes = null;
        }
        if (!mounted) return;

        if (pngBytes != null && pngBytes.isNotEmpty) {
          await shareAdminExport(
            bytes: pngBytes,
            fileName: poster
                ? 'gym-enrollment-$id-poster.png'
                : 'gym-enrollment-$id-qr.png',
            mimeType: 'image/png',
            subject: '$gymName · $linkTitle',
            context: context,
          );
          return;
        }

        await shareAdminExport(
          bytes: svgBytes,
          fileName: poster
              ? 'gym-enrollment-$id-poster.svg'
              : 'gym-enrollment-$id.svg',
          mimeType: 'image/svg+xml',
          subject: '$gymName · $linkTitle',
          context: context,
        );
        return;
      }

      if (publicUrl.isNotEmpty) {
        await shareAdminText(
          text: 'Join $gymName ($linkTitle): $publicUrl',
          subject: '$gymName · $linkTitle',
          context: context,
        );
        if (mounted) {
          const msg = 'Shared enrollment link (QR image unavailable right now).';
          setState(() {
            _actionMessage = msg;
            _actionIsError = false;
          });
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text(msg)));
        }
        return;
      }

      throw StateError('Unable to load QR image');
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

  Future<void> _displayQr(
    Map<String, dynamic> link, {
    bool posterMode = false,
  }) async {
    final id = _asInt(link['id']);
    if (id == null) return;
    final branchName = _linkBranchName(link);
    final linkTitle = _linkTitle(link, branchName);
    final publicUrl = _linkPublicUrl(link);
    final isActive = _isLinkActive(link);
    final gymName = _activeGymLabel();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _EnrollmentQrDisplaySheet(
        linkId: id,
        linkTitle: linkTitle,
        gymName: gymName,
        branchName: branchName,
        publicUrl: publicUrl,
        isActive: isActive,
        initialPosterMode: posterMode,
        loadSvgBytes: () => _tryFetchSvg(id, poster: false),
        onCopyLink: publicUrl.isEmpty ? null : () => _copyLink(publicUrl),
        onShare: (poster) => _shareQr(link, poster: poster),
      ),
    );
  }

  Widget _buildOverview(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final links = _links;
    final submissions = _submissions;
    final waitingData = _loading && _data.isEmpty;
    final linkCount = waitingData ? null : links.length;
    final activeCount = waitingData
        ? null
        : links.where(_isLinkActive).length;
    final submissionCount = waitingData ? null : submissions.length;

    final primary = _primaryLink;
    final primaryUrl = primary == null ? '' : _linkPublicUrl(primary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Self-enrollment', style: theme.titleMedium),
              const SizedBox(height: 8),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildMetric(theme, 'QR links', linkCount),
                    const VerticalDivider(width: 1, color: AppColors.stroke),
                    _buildMetric(theme, 'Active', activeCount),
                    const VerticalDivider(width: 1, color: AppColors.stroke),
                    _buildMetric(theme, 'Submissions', submissionCount),
                  ],
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.stroke),
        const SizedBox(height: 12),
        GradientButton(
          label: 'Share desk poster',
          icon: Icons.print_outlined,
          expanded: true,
          onPressed: _busy || primary == null
              ? null
              : () => _shareQr(primary, poster: true),
        ),
        const SizedBox(height: 8),
        GradientButton(
          label: 'Copy primary link',
          icon: Icons.copy_rounded,
          variant: GradientButtonVariant.secondary,
          expanded: true,
          onPressed: _busy || primaryUrl.isEmpty
              ? null
              : () => _copyLink(primaryUrl),
        ),
        if (_actionMessage != null) ...[
          const SizedBox(height: 8),
          Text(
            _actionMessage!,
            style: theme.bodySmall?.copyWith(
              color: _actionIsError ? AppColors.error : AppColors.success,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            _buildTab(
              _EnrollmentTab.links,
              'QR links',
              Icons.qr_code_2_rounded,
            ),
            _buildTab(
              _EnrollmentTab.submissions,
              'Submissions',
              Icons.how_to_reg_rounded,
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildMetric(TextTheme theme, String label, int? value) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(value?.toString() ?? '—', style: theme.headlineMedium),
            Text(label, style: theme.bodySmall, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  AtlasPillTab _buildTab(_EnrollmentTab tab, String label, IconData icon) {
    return AtlasPillTab(
      label: label,
      icon: icon,
      active: _selectedTab == tab,
      activeColor: AppColors.primary,
      activeBorderColor: AppColors.primaryBright,
      inactiveColor: AppColors.textSecondary,
      compact: true,
      onTap: () {
        if (_selectedTab == tab) return;
        setState(() => _selectedTab = tab);
      },
    );
  }

  Widget _buildEmptySection(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String message,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 21, color: AppColors.primary),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            message,
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final links = _links;
    final submissions = _submissions;
    final showLinks = _selectedTab == _EnrollmentTab.links;
    final sectionTitle = showLinks
        ? 'Enrollment QR links'
        : 'Recent submissions';

    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.primary,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                sectionTitle,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          if (_loading && _data.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(
                label: 'Loading self-enrollment QR links and submissions…',
              ),
            )
          else if (_error != null && _data.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _load),
            )
          else if (showLinks) ...[
            if (links.isEmpty)
              SliverToBoxAdapter(
                child: _buildEmptySection(
                  context,
                  icon: Icons.qr_code_2_rounded,
                  title: 'No enrollment links available',
                  message:
                      'Enrollment QR links for your gym and branches will appear here.',
                ),
              )
            else
              SliverList.builder(
                itemCount: links.length,
                itemBuilder: (context, index) =>
                    _buildLinkCard(context, links[index]),
              ),
          ] else ...[
            if (submissions.isEmpty)
              SliverToBoxAdapter(
                child: _buildEmptySection(
                  context,
                  icon: Icons.how_to_reg_rounded,
                  title: 'No self-enrollment submissions yet',
                  message:
                      'Members who register using your QR posters or links will show up here.',
                ),
              )
            else
              SliverList.builder(
                itemCount: submissions.length,
                itemBuilder: (context, index) =>
                    _buildSubmissionCard(context, submissions[index]),
              ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Widget _buildLinkCard(BuildContext context, Map<String, dynamic> link) {
    final theme = Theme.of(context).textTheme;
    final id = _asInt(link['id']);
    final branchName = _linkBranchName(link);
    final title = _linkTitle(link, branchName);
    final isActive = _isLinkActive(link);
    final submissionsCount =
        _asInt(
          link['submissions_count'] ??
              link['enrollments_count'] ??
              link['uses_count'],
        ) ??
        0;
    final publicUrl = _linkPublicUrl(link);

    final menuButton = (publicUrl.isEmpty && id == null)
        ? null
        : PopupMenuButton<_EnrollmentLinkAction>(
            tooltip: 'Link actions',
            enabled: !_busy,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            icon: const Icon(
              Icons.more_vert_rounded,
              size: 20,
              color: AppColors.textSecondary,
            ),
            onSelected: (action) {
              switch (action) {
                case _EnrollmentLinkAction.displayQr:
                  _displayQr(link, posterMode: false);
                case _EnrollmentLinkAction.displayPoster:
                  _displayQr(link, posterMode: true);
                case _EnrollmentLinkAction.copy:
                  _copyLink(publicUrl);
                case _EnrollmentLinkAction.shareQr:
                  _shareQr(link, poster: false);
                case _EnrollmentLinkAction.sharePoster:
                  _shareQr(link, poster: true);
                case _EnrollmentLinkAction.toggle:
                  if (id != null) _toggleLink(id, isActive);
                case _EnrollmentLinkAction.rotate:
                  if (id != null) _rotateLink(id);
              }
            },
            itemBuilder: (context) => [
              if (id != null) ...[
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.displayQr,
                  child: Row(
                    children: [
                      Icon(Icons.qr_code_2_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Display QR'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.displayPoster,
                  child: Row(
                    children: [
                      Icon(Icons.auto_awesome_mosaic_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('Display Poster'),
                    ],
                  ),
                ),
              ],
              if (publicUrl.isNotEmpty)
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.copy,
                  child: Row(
                    children: [
                      Icon(Icons.copy_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Copy Link'),
                    ],
                  ),
                ),
              if (id != null) ...[
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.shareQr,
                  child: Row(
                    children: [
                      Icon(Icons.qr_code_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Share QR'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.sharePoster,
                  child: Row(
                    children: [
                      Icon(Icons.print_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('Share Poster'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: _EnrollmentLinkAction.toggle,
                  child: Row(
                    children: [
                      Icon(
                        isActive
                            ? Icons.pause_circle_outline_rounded
                            : Icons.play_circle_outline_rounded,
                        size: 18,
                        color: isActive ? AppColors.warning : AppColors.success,
                      ),
                      const SizedBox(width: 10),
                      Text(isActive ? 'Disable' : 'Enable'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: _EnrollmentLinkAction.rotate,
                  child: Row(
                    children: [
                      Icon(Icons.autorenew_rounded, size: 18),
                      SizedBox(width: 10),
                      Text('Rotate Link'),
                    ],
                  ),
                ),
              ],
            ],
          );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: title,
        subtitle: branchName ?? 'Gym-wide (All branches)',
        icon: Icons.qr_code_scanner_rounded,
        onTap: id == null ? null : () => _displayQr(link),
        badge: StatusBadge(
          label: isActive ? 'Active' : 'Disabled',
          color: isActive ? AppColors.success : AppColors.warning,
        ),
        trailing: menuButton,
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _metricCell(
                    theme,
                    'Branch scope',
                    branchName ?? 'All branches',
                  ),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _metricCell(theme, 'Sign-ups', '$submissionsCount'),
                ],
              ),
            ),
            if (publicUrl.isNotEmpty) ...[
              const Divider(height: 16, color: AppColors.stroke),
              InkWell(
                onTap: () => _copyLink(publicUrl),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.link_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          publicUrl,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSubmissionCard(
    BuildContext context,
    Map<String, dynamic> submission,
  ) {
    final theme = Theme.of(context).textTheme;
    final userMap =
        submission['user'] as Map? ?? submission['member'] as Map?;
    final branchMap = submission['branch'] as Map?;
    final linkMap = submission['link'] as Map?;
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
    final linkName = _nonEmptyText(linkMap?['name']);
    final statusRaw =
        _nonEmptyText(submission['outcome']) ??
        _nonEmptyText(submission['status']) ??
        'completed';
    final submittedAt = prettyDateTime(
      submission['submitted_at'] ?? submission['created_at'],
    );
    final avatarUrl = _nonEmptyText(userMap?['avatar']);
    final subtitleParts = [
      if (email.isNotEmpty) email,
      if (phone.isNotEmpty) phone,
    ];

    final badgeColor = switch (statusRaw.toLowerCase()) {
      'enrolled' || 'completed' || 'approved' || 'active' => AppColors.success,
      'pending' => AppColors.warning,
      'rejected' || 'failed' => AppColors.error,
      _ => AppColors.primary,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: name,
        subtitle: subtitleParts.isEmpty ? branch : subtitleParts.join(' · '),
        icon: Icons.how_to_reg_rounded,
        leading: avatarUrl == null
            ? null
            : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  avatarUrl,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const AttendanceEntryIcon(icon: Icons.how_to_reg_rounded),
                ),
              ),
        badge: StatusBadge(label: statusRaw, color: badgeColor),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _metricCell(theme, 'Branch', branch),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _metricCell(theme, 'Submitted', submittedAt),
                ],
              ),
            ),
            if (linkName != null) ...[
              const Divider(height: 16, color: AppColors.stroke),
              Row(
                children: [
                  const Icon(
                    Icons.qr_code_2_rounded,
                    size: 15,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Via $linkName',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metricCell(TextTheme theme, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.titleSmall,
          ),
        ],
      ),
    );
  }
}

class _EnrollmentQrDisplaySheet extends StatefulWidget {
  const _EnrollmentQrDisplaySheet({
    required this.linkId,
    required this.linkTitle,
    required this.gymName,
    required this.branchName,
    required this.publicUrl,
    required this.isActive,
    this.initialPosterMode = false,
    required this.loadSvgBytes,
    required this.onCopyLink,
    required this.onShare,
  });

  final int linkId;
  final String linkTitle;
  final String gymName;
  final String? branchName;
  final String publicUrl;
  final bool isActive;
  final bool initialPosterMode;
  final Future<Uint8List?> Function() loadSvgBytes;
  final VoidCallback? onCopyLink;
  final Future<void> Function(bool poster) onShare;

  @override
  State<_EnrollmentQrDisplaySheet> createState() =>
      _EnrollmentQrDisplaySheetState();
}

class _EnrollmentQrDisplaySheetState extends State<_EnrollmentQrDisplaySheet> {
  bool _loading = true;
  late bool _posterMode = widget.initialPosterMode;
  ui.Path? _qrPath;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final bytes = await widget.loadSvgBytes();
    final parsed = bytes == null ? null : extractSelfEnrollmentQrPath(bytes);
    if (!mounted) return;
    setState(() {
      _qrPath = parsed;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final scopeLabel = widget.branchName ?? 'Gym-wide (All branches)';

    return AttendanceSheetFrame(
      title: 'Display QR',
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
              children: [
                AtlasPillTabBar(
                  surface: AppColors.surfaceSoft,
                  borderColor: AppColors.stroke,
                  expand: true,
                  children: [
                    AtlasPillTab(
                      label: 'QR Code',
                      icon: Icons.qr_code_2_rounded,
                      active: !_posterMode,
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      compact: true,
                      onTap: () => setState(() => _posterMode = false),
                    ),
                    AtlasPillTab(
                      label: 'Desk Poster',
                      icon: Icons.print_outlined,
                      active: _posterMode,
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      compact: true,
                      onTap: () => setState(() => _posterMode = true),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.linkTitle, style: theme.titleLarge),
                          const SizedBox(height: 2),
                          Text(scopeLabel, style: theme.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusBadge(
                      label: widget.isActive ? 'Active' : 'Disabled',
                      color: widget.isActive
                          ? AppColors.success
                          : AppColors.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: LoadingState(label: 'Rendering QR code…'),
                  )
                else if (_qrPath == null)
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.stroke),
                    ),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.qr_code_2_rounded,
                          size: 44,
                          color: AppColors.primary,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'QR preview unavailable',
                          style: theme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Could not load the QR graphic right now. You can retry or copy the direct enrollment link below.',
                          style: theme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                else if (_posterMode)
                  _buildPosterPreview(theme, scopeLabel)
                else
                  _buildQrPreview(theme, scopeLabel),
                if (widget.publicUrl.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  InkWell(
                    onTap: widget.onCopyLink,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.link_rounded,
                            size: 17,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.publicUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodySmall?.copyWith(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const Icon(
                            Icons.copy_rounded,
                            size: 15,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.stroke),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Row(
              children: [
                if (widget.onCopyLink != null) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: widget.onCopyLink,
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: const Text('Copy Link'),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: GradientButton(
                    label: _posterMode ? 'Share Poster' : 'Share QR',
                    icon: Icons.share_rounded,
                    expanded: true,
                    onPressed: () {
                      Navigator.pop(context);
                      widget.onShare(_posterMode);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQrPreview(TextTheme theme, String scopeLabel) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.stroke),
            ),
            child: AspectRatio(
              aspectRatio: 1,
              child: CustomPaint(
                painter: SelfEnrollmentQrPainter(
                  qrPath: _qrPath!,
                  padding: 8,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Point camera to enroll',
            style: theme.titleMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            '${widget.gymName} · $scopeLabel',
            style: theme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  Widget _buildPosterPreview(TextTheme theme, String scopeLabel) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF0F172A),
            Color(0xFF1E2987),
            Color(0xFF3641F5),
          ],
          stops: [0.0, 0.52, 1.0],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1E2987).withValues(alpha: 0.28),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: -54,
            right: -54,
            child: Container(
              width: 170,
              height: 170,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    AppColors.primaryBright.withValues(alpha: 0.45),
                    Colors.transparent,
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.10),
                  width: 1.5,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Text(
                    'GYMATLAS · WALK-IN ENROLLMENT',
                    style: theme.labelSmall?.copyWith(
                      color: Colors.white,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w800,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  widget.gymName,
                  style: theme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  '$scopeLabel · Join in under 60 seconds',
                  style: theme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.84),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF060B2E).withValues(alpha: 0.30),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.stroke),
                        ),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: CustomPaint(
                            painter: SelfEnrollmentQrPainter(
                              qrPath: _qrPath!,
                              foregroundColor: const Color(0xFF141D6B),
                              padding: 8,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5FF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '1. Scan QR  ·  2. Fill profile  ·  3. Start training',
                          style: theme.labelSmall?.copyWith(
                            color: const Color(0xFF1E2987),
                            fontWeight: FontWeight.w800,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Open your camera and point at the code above',
                  style: theme.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 2),
                Text(
                  'Secure walk-in registration · Powered by GymAtlas',
                  style: theme.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
