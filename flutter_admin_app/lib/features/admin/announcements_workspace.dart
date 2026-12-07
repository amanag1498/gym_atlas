import 'package:flutter/material.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

class AnnouncementsWorkspace extends StatefulWidget {
  const AnnouncementsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<AnnouncementsWorkspace> createState() => _AnnouncementsWorkspaceState();
}

class _AnnouncementsWorkspaceState extends State<AnnouncementsWorkspace> {
  List<AttendanceMember> _items = const [];
  List<AttendanceMember> _branches = const [];
  int? _branchId;
  int _page = 0;
  int _lastPage = 1;
  int _request = 0;
  int? _total;
  bool _loading = true;
  String? _error;

  bool get _branchManager => widget.appUser.activeRole == 'branch_manager';
  bool get _canSend =>
      _branchManager ||
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.hasAnyPermission([
        'announcement.manage',
        'send_announcements',
      ]);

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _load(includeBranches: true);
  }

  Future<void> _load({bool includeBranches = false, bool more = false}) async {
    final request = ++_request;
    final page = more ? _page + 1 : 1;
    final branchId = _branchId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection(
          '/gym/announcements',
          page: page,
          perPage: 20,
          queryParameters: {
            'branch_id': branchId,
          },
        ),
        if (includeBranches) _loadBranches(),
      ]);
      if (!mounted || request != _request) return;
      final history = results.first;
      setState(() {
        if (includeBranches) _branches = results.last.items;
        _items = more ? [..._items, ...history.items] : history.items;
        _page = history.currentPage;
        _lastPage = history.lastPage;
        _total = history.total;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<PaginatedResponse<AttendanceMember>> _loadBranches() async {
    try {
      return await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
    } catch (_) {
      final gymId = widget.repository.activeGymId;
      final branches = widget.appUser.branches
          .where(
            (branch) =>
                gymId == null || attendanceRecordId(branch['gym_id']) == gymId,
          )
          .toList();
      return PaginatedResponse(
        items: branches,
        currentPage: 1,
        lastPage: 1,
        total: branches.length,
      );
    }
  }

  Future<void> _compose() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _AnnouncementComposer(
        repository: widget.repository,
        gymId:
            widget.repository.activeGymId ??
            attendanceRecordId(widget.appUser.gyms.firstOrNull?['id']),
        role: widget.appUser.activeRole,
        branches: _branches,
        initialBranchId: _branchId,
      ),
    );
    if (!mounted || result == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result ? 'Announcement scheduled.' : 'Announcement sent.',
        ),
      ),
    );
    await _load();
  }

  String _audience(AttendanceMember item) => switch (item['audience_type']) {
    'gym_wide' => 'All gym members',
    'branch_specific' =>
      (item['branch'] as Map?)?['name']?.toString() ?? 'Branch members',
    'selected_members' => 'Selected members',
    _ => 'Announcement',
  };

  String _status(AttendanceMember item) => switch (item['status']) {
    'scheduled' => 'Scheduled',
    'processing' => 'Processing',
    'sent' || null => 'Sent',
    'failed' => 'Failed',
    _ => item['status']?.toString() ?? 'Sent',
  };

  Color _statusColor(AttendanceMember item) => switch (item['status']) {
    'sent' || null => AppColors.success,
    'scheduled' => AppColors.info,
    'processing' => AppColors.warning,
    'failed' => AppColors.error,
    _ => AppColors.primary,
  };

  Future<void> _details(AttendanceMember item) async {
    final id = attendanceRecordId(item['id']);
    if (id == null) return;
    final delete = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: item['title']?.toString() ?? 'Announcement',
        sections: [
          MemberSheetPanel(
            title: _audience(item),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                StatusBadge(label: _status(item), color: _statusColor(item)),
                if (item['send_at'] ?? item['created_at'] case final time?)
                  Text(prettyDateTime(time)),
                SelectableText(item['message']?.toString() ?? ''),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (item['recipient_count'] != null)
            MemberSheetPanel(child: _delivery(item)),
        ],
        footer: _canSend
            ? OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: const Text('Delete announcement'),
                onPressed: () => Navigator.pop(sheetContext, true),
              )
            : null,
      ),
    );
    if (!mounted || delete != true) return;
    await _confirmAndDelete(item);
  }

  Future<void> _confirmAndDelete(AttendanceMember item) async {
    final id = attendanceRecordId(item['id']);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Delete announcement?',
        message: item['status'] == 'scheduled'
            ? 'This scheduled announcement will no longer be sent.'
            : 'This removes the announcement from history.',
        confirmLabel: 'Delete',
        isDestructive: true,
      ),
    );
    if (!mounted || confirmed != true) return;
    try {
      await widget.repository.deleteAnnouncement(widget.appUser.activeRole, id);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Announcement deleted.')));
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
  }

  Widget _delivery(AttendanceMember item) => AdminMetricStrip(
    metrics: [
      if (item['recipient_count'] case final count?)
        (label: 'Recipients', value: '$count'),
      if (item['read_recipients_count'] case final count?)
        (label: 'Read', value: '$count'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () => _load(includeBranches: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (_canSend)
            GradientButton(
              label: 'New announcement',
              icon: Icons.add_rounded,
              expanded: true,
              onPressed: _loading || _branches.isEmpty && _branchManager
                  ? null
                  : _compose,
            ),
          const SizedBox(height: 16),
          Text(
            _total == null ? 'History' : 'History ($_total)',
            style: theme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (_error case final message?)
            ErrorState(
              message: message,
              onRetry: () => _load(includeBranches: true),
            )
          else if (_loading && _page == 0)
            const LoadingState(label: 'Loading announcements…')
          else if (!_loading && _items.isEmpty)
            const EmptyState(
              title: 'No announcements yet',
              message:
                  'Announcements sent or scheduled for this scope will appear here.',
              icon: Icons.campaign_outlined,
            ),
          for (final item in _items)
            _buildHistoryCard(theme, item),
          if (_loading && _page > 0) const LinearProgressIndicator(),
          if (_page > 0 && _page < _lastPage && _error == null)
            Center(
              child: OutlinedButton(
                onPressed: _loading ? null : () => _load(more: true),
                child: const Text('Load more'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHistoryCard(TextTheme theme, AttendanceMember item) {
    final isScheduled = item['status'] == 'scheduled';
    final recipientCount = attendanceRecordId(item['recipient_count']);
    final readCount = attendanceRecordId(item['read_recipients_count']);
    final creatorName = (item['creator'] as Map?)?['name']?.toString().trim();
    final message = item['message']?.toString().trim() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: item['title']?.toString() ?? 'Announcement',
        subtitle: _audience(item),
        icon: Icons.campaign_outlined,
        badge: StatusBadge(label: _status(item), color: _statusColor(item)),
        onTap: () => _details(item),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _announcementMetric(
                    theme,
                    isScheduled ? 'Scheduled for' : 'Sent',
                    prettyDateTime(item['send_at'] ?? item['created_at']),
                  ),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _announcementMetric(
                    theme,
                    'Reach',
                    recipientCount == null
                        ? _audience(item)
                        : '$recipientCount ${recipientCount == 1 ? 'member' : 'members'}',
                    subtitle: readCount != null
                        ? '$readCount read'
                        : (isScheduled ? 'Pending delivery' : null),
                  ),
                ],
              ),
            ),
            if ((creatorName != null && creatorName.isNotEmpty) ||
                message.isNotEmpty) ...[
              const Divider(height: 16, color: AppColors.stroke),
              if (creatorName != null && creatorName.isNotEmpty) ...[
                Text('Sent by $creatorName', style: theme.bodySmall),
                if (message.isNotEmpty) const SizedBox(height: 4),
              ],
              if (message.isNotEmpty)
                Text(
                  message,
                  style: theme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ],
        ),
        actions: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton.icon(
              onPressed: () => _details(item),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('View'),
            ),
            if (_canSend)
              TextButton.icon(
                onPressed: () => _confirmAndDelete(item),
                style: TextButton.styleFrom(foregroundColor: AppColors.error),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _announcementMetric(
    TextTheme theme,
    String label,
    String value, {
    String? subtitle,
  }) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: theme.titleSmall),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.labelSmall?.copyWith(color: AppColors.textMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

enum _Audience {
  gym('gym_wide', 'All gym members'),
  branch('branch_specific', 'Branch members'),
  selected('selected_members', 'Selected members');

  const _Audience(this.value, this.label);
  final String value;
  final String label;
}

class _AnnouncementComposer extends StatefulWidget {
  const _AnnouncementComposer({
    required this.repository,
    required this.gymId,
    required this.role,
    required this.branches,
    required this.initialBranchId,
  });
  final AdminRepository repository;
  final int? gymId;
  final String role;
  final List<AttendanceMember> branches;
  final int? initialBranchId;

  @override
  State<_AnnouncementComposer> createState() => _AnnouncementComposerState();
}

class _AnnouncementComposerState extends State<_AnnouncementComposer> {
  final _title = TextEditingController();
  final _message = TextEditingController();
  final _members = <int, AttendanceMember>{};
  late final bool _branchManager = widget.role == 'branch_manager';
  late _Audience _audience = _branchManager ? _Audience.branch : _Audience.gym;
  late int? _branchId =
      widget.branches.any(
        (branch) => attendanceRecordId(branch['id']) == widget.initialBranchId,
      )
      ? widget.initialBranchId
      : attendanceRecordId(widget.branches.firstOrNull?['id']);
  DateTime? _sendAt;
  bool _busy = false;
  String? _error;
  bool get _branchRequired => _branchManager || _audience == _Audience.branch;

  @override
  void dispose() {
    _title.dispose();
    _message.dispose();
    super.dispose();
  }

  Future<void> _pickMembers() async {
    Future<PaginatedResponse<AttendanceMember>> load() =>
        widget.repository.fetchCollection(
          '/gym/announcements/member-options',
          perPage: 100,
          queryParameters: {'branch_id': _branchId},
        );
    var request = load();
    final selection = Map<int, AttendanceMember>.of(_members);
    final result = await showModalBottomSheet<Map<int, AttendanceMember>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) => AttendanceSheetFrame(
          title: 'Select recipients',
          child: FutureBuilder<PaginatedResponse<AttendanceMember>>(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LoadingState(label: 'Loading members…');
              }
              if (snapshot.hasError) {
                return ErrorState(
                  message: userFacingError(snapshot.error!),
                  onRetry: () => update(() => request = load()),
                );
              }
              return Column(
                children: [
                  Expanded(
                    child: AttendanceMemberList(
                      members: snapshot.data?.items ?? const [],
                      selectedIds: selection.keys.toSet(),
                      onSelected: (member) {
                        final id = attendanceRecordId(member['id']);
                        if (id == null) return;
                        update(() {
                          if (selection.remove(id) == null) {
                            selection[id] = member;
                          }
                        });
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: GradientButton(
                      label: 'Use ${selection.length} selected',
                      expanded: true,
                      onPressed: () => Navigator.pop(sheetContext, selection),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    if (mounted && result != null) {
      setState(() {
        _members
          ..clear()
          ..addAll(result);
      });
    }
  }

  Future<void> _pickSchedule() async {
    final today = indiaToday();
    final date = await showDatePicker(
      context: context,
      currentDate: today,
      firstDate: today,
      initialDate: _sendAt ?? today,
      lastDate: today.add(const Duration(days: 365)),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        _sendAt ?? indiaNow().add(const Duration(hours: 1)),
      ),
    );
    if (mounted && time != null) {
      setState(
        () => _sendAt = indiaDateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> _send() async {
    final title = _title.text.trim();
    final text = _message.text.trim();
    final time = _sendAt;
    final error = switch ((
      title.isEmpty || text.isEmpty,
      _branchRequired && _branchId == null,
      _audience == _Audience.selected && _members.isEmpty,
      time != null && !time.isAfter(indiaNow()),
    )) {
      (true, _, _, _) => 'Enter a title and message.',
      (_, true, _, _) => 'Choose a branch.',
      (_, _, true, _) => 'Select at least one member.',
      (_, _, _, true) => 'Choose a delivery time in the future.',
      _ => null,
    };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.publishAnnouncement(widget.role, {
        if (widget.gymId != null) 'gym_id': widget.gymId,
        'branch_id': _audience == _Audience.gym ? null : _branchId,
        'audience_type': _audience.value,
        'title': title,
        'message': text,
        if (_audience == _Audience.selected)
          'member_ids': _members.keys.toList(),
        if (time != null) 'send_at': time.toUtc().toIso8601String(),
      });
      if (mounted) Navigator.pop(context, time != null);
    } catch (failure) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = userFacingError(failure);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => MemberTaskSheet(
    title: 'New announcement',
    busy: _busy,
    sections: [
      MemberSheetPanel(
        title: 'Audience',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            DropdownButtonFormField<_Audience>(
              initialValue: _audience,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Send to'),
              items: [
                for (final audience in _Audience.values)
                  if (!_branchManager || audience != _Audience.gym)
                    DropdownMenuItem(
                      value: audience,
                      child: Text(audience.label),
                    ),
              ],
              onChanged: _busy
                  ? null
                  : (value) => setState(() {
                      _audience = value!;
                      if (_branchRequired) {
                        _branchId ??= attendanceRecordId(
                          widget.branches.firstOrNull?['id'],
                        );
                      }
                      _members.clear();
                    }),
            ),
            if (_audience != _Audience.gym)
              DropdownButtonFormField<int?>(
                key: ValueKey(_audience),
                initialValue: _branchId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Branch'),
                items: [
                  if (!_branchRequired)
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All accessible branches'),
                    ),
                  for (final branch in widget.branches)
                    DropdownMenuItem(
                      value: attendanceRecordId(branch['id']),
                      child: Text(branch['name']?.toString() ?? 'Branch'),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _branchId = value;
                        _members.clear();
                      }),
              ),
            if (_audience == _Audience.selected)
              OutlinedButton.icon(
                onPressed: _busy || _branchRequired && _branchId == null
                    ? null
                    : _pickMembers,
                icon: const Icon(Icons.group_add_outlined),
                label: Text(
                  _members.isEmpty
                      ? 'Select members'
                      : 'Edit ${_members.length} recipients',
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      MemberSheetPanel(
        title: 'Message',
        child: Column(
          spacing: 12,
          children: [
            TextField(
              controller: _title,
              enabled: !_busy,
              maxLength: 255,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            TextField(
              controller: _message,
              enabled: !_busy,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(labelText: 'Message'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      MemberSheetPanel(
        title: 'Delivery',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickSchedule,
              icon: const Icon(Icons.schedule_rounded),
              label: Text(
                _sendAt == null
                    ? 'Schedule for later'
                    : '${DateFormat('d MMM, h:mm a').format(_sendAt!)} IST',
              ),
            ),
            if (_sendAt != null)
              TextButton(
                onPressed: _busy ? null : () => setState(() => _sendAt = null),
                child: const Text('Send now instead'),
              ),
          ],
        ),
      ),
    ],
    footer: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (_error case final message?)
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        GradientButton(
          label: _sendAt == null
              ? 'Send announcement'
              : 'Schedule announcement',
          icon: _sendAt == null ? Icons.send_rounded : Icons.schedule_rounded,
          expanded: true,
          loading: _busy,
          onPressed: _busy ? null : _send,
        ),
      ],
    ),
  );
}
