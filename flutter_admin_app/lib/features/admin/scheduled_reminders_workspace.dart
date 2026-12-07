import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/india_time.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

enum _ReminderStatusTab { all, pending, sent }

class ScheduledRemindersWorkspace extends StatefulWidget {
  const ScheduledRemindersWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    this.onOpenMemberDetail,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic> member)? onOpenMemberDetail;

  @override
  State<ScheduledRemindersWorkspace> createState() =>
      _ScheduledRemindersWorkspaceState();
}

class _ScheduledRemindersWorkspaceState
    extends State<ScheduledRemindersWorkspace> {
  static const Map<String, String> _defaultTypeLabels = {
    'membership_expiry': 'Membership Expiry',
    'payment_due': 'Payment Due',
    'custom_due': 'Custom Due',
    'attendance_inactivity': 'Attendance Inactivity',
    'workout_reminder': 'Workout Reminder',
    'missed_workout_follow_up': 'Missed Workout Follow Up',
    'workout_streak': 'Workout Streak',
  };

  final TextEditingController _searchController = TextEditingController();

  _ReminderStatusTab _selectedTab = _ReminderStatusTab.all;
  String? _selectedType;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  List<Map<String, dynamic>> _items = const [];
  Map<String, String> _types = const {};
  int _page = 1;
  int _lastPage = 1;
  int? _totalCount;
  int? _pendingCount;
  int? _sentCount;
  int _requestId = 0;

  bool get _hasMore => _page < _lastPage;

  String? get _statusQuery => switch (_selectedTab) {
    _ReminderStatusTab.pending => 'pending',
    _ReminderStatusTab.sent => 'sent',
    _ReminderStatusTab.all => null,
  };

  Map<String, String> get _availableTypes => {
    ..._defaultTypeLabels,
    ..._types,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final requestId = ++_requestId;
    final targetPage = more ? _page + 1 : 1;
    setState(() {
      if (more) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final result = await widget.repository.fetchScheduledReminders(
        page: targetPage,
        perPage: 20,
        status: _statusQuery,
        type: _selectedType,
        search: _searchController.text.trim(),
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _items = more ? [..._items, ...result.items] : result.items;
        _page = result.currentPage;
        _lastPage = result.lastPage;
        _totalCount = result.total;
        if (result.pendingCount != null) _pendingCount = result.pendingCount;
        if (result.sentCount != null) _sentCount = result.sentCount;
        if (result.types.isNotEmpty) _types = result.types;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      if (more) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(userFacingError(error))));
      } else {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  Future<void> _openFilterSheet() async {
    var draftType = _selectedType;
    final typeMap = _availableTypes;
    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => MemberTaskSheet(
          title: 'Filter reminders',
          sections: [
            MemberSheetPanel(
              title: 'Reminder type',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  _ChoiceOptionTile(
                    icon: Icons.all_inclusive_rounded,
                    label: 'All types',
                    selected: draftType == null,
                    onTap: () => setSheetState(() => draftType = null),
                  ),
                  for (final entry in typeMap.entries)
                    _ChoiceOptionTile(
                      icon: _typeIcon(entry.key),
                      label: entry.value,
                      selected: draftType == entry.key,
                      onTap: () => setSheetState(() => draftType = entry.key),
                    ),
                ],
              ),
            ),
          ],
          footer: Row(
            children: [
              if (draftType != null) ...[
                TextButton(
                  onPressed: () => setSheetState(() => draftType = null),
                  child: const Text('Reset'),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: GradientButton(
                  label: 'Apply filters',
                  icon: Icons.check_rounded,
                  expanded: true,
                  onPressed: () => Navigator.pop(sheetContext, true),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (applied == true && mounted) {
      setState(() => _selectedType = draftType);
      await _load();
    }
  }

  Future<void> _openRunEngineSheet({String? preselectedType}) async {
    var selectedType = preselectedType ?? _selectedType;
    var running = false;
    String? sheetError;
    final typeMap = _availableTypes;
    final gymId =
        widget.repository.activeGymId ??
        attendanceRecordId(widget.appUser.gyms.firstOrNull?['id']);
    final branchId = widget.repository.activeBranchId;

    final processedCount = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final theme = Theme.of(context).textTheme;
          return MemberTaskSheet(
            title: 'Run due reminders',
            busy: running,
            sections: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.info.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.info.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.schedule_send_rounded,
                      size: 18,
                      color: AppColors.info,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Evaluates pending reminders due now for the active gym/branch scope and dispatches queued notifications.',
                        style: theme.bodySmall?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MemberSheetPanel(
                title: 'Reminder scope',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    _ChoiceOptionTile(
                      icon: Icons.bolt_rounded,
                      label: 'All due reminders',
                      subtitle: 'Process every due reminder type',
                      selected: selectedType == null,
                      onTap: running
                          ? null
                          : () => setSheetState(() => selectedType = null),
                    ),
                    for (final entry in typeMap.entries)
                      _ChoiceOptionTile(
                        icon: _typeIcon(entry.key),
                        label: entry.value,
                        selected: selectedType == entry.key,
                        onTap: running
                            ? null
                            : () =>
                                setSheetState(() => selectedType = entry.key),
                      ),
                  ],
                ),
              ),
              if (sheetError != null) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    sheetError!,
                    style: const TextStyle(color: AppColors.error),
                  ),
                ),
              ],
            ],
            footer: GradientButton(
              label: running ? 'Running reminders...' : 'Run reminders now',
              icon: Icons.play_arrow_rounded,
              loading: running,
              expanded: true,
              onPressed: running
                  ? null
                  : () async {
                      setSheetState(() {
                        running = true;
                        sheetError = null;
                      });
                      try {
                        final count = await widget.repository.runReminderEngine({
                          if (selectedType != null) 'type': selectedType,
                          if (gymId != null) 'gym_id': gymId,
                          if (branchId != null) 'branch_id': branchId,
                        });
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop(count);
                        }
                      } catch (error) {
                        if (sheetContext.mounted) {
                          setSheetState(() {
                            running = false;
                            sheetError = userFacingError(error);
                          });
                        }
                      }
                    },
            ),
          );
        },
      ),
    );
    if (processedCount != null && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Processed $processedCount due ${processedCount == 1 ? 'reminder' : 'reminders'}.',
            ),
          ),
        );
      await _load();
    }
  }

  Future<void> _openDetailSheet(Map<String, dynamic> item) async {
    final user = _rMap(item['user']);
    final userId = attendanceRecordId(item['user_id'] ?? user['id']);
    final branch = _rMap(item['branch']);
    final membership = _rMap(item['membership']);
    final plan = _rMap(membership['membership_plan']);
    final payload = _rMap(item['payload']);
    final type = _rText(item['type']) ?? 'reminder';
    final typeLabel = _typeLabel(type);
    final status = _rText(item['status']) ?? 'pending';
    final isDue = _isDuePending(item);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: _rText(item['title']) ?? typeLabel,
        sections: [
          if (user.isNotEmpty) ...[
            MemberSheetRecipient(
              member: {
                ...user,
                if (userId != null) 'id': userId,
              },
            ),
            const SizedBox(height: 12),
          ],
          MemberSheetPanel(
            title: 'Schedule & status',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusBadge(
                      label: _statusLabel(status),
                      color: _statusColor(status),
                    ),
                    StatusBadge(
                      label: typeLabel,
                      color: AppColors.primary,
                      icon: _typeIcon(type),
                    ),
                  ],
                ),
                const Divider(height: 4, color: AppColors.stroke),
                if (_rText(branch['name']) case final branchName?)
                  _DetailRow(label: 'Branch', value: branchName),
                if (_rText(plan['name']) case final planName?)
                  _DetailRow(label: 'Membership plan', value: planName),
                _DetailRow(
                  label: 'Scheduled for',
                  value: prettyDateTime(item['scheduled_for']),
                ),
                if (item['sent_at'] != null)
                  _DetailRow(
                    label: 'Sent at',
                    value: prettyDateTime(item['sent_at']),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Message',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Text(
                  _rText(item['title']) ?? typeLabel,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                SelectableText(
                  _rText(item['body']) ??
                      _rText(item['message']) ??
                      'No message body recorded.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (payload.isNotEmpty) ...[
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: 'Metadata',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  for (final entry in payload.entries)
                    _DetailRow(
                      label: _humanizeKey(entry.key),
                      value: entry.value?.toString() ?? '—',
                    ),
                ],
              ),
            ),
          ],
        ],
        footer: (widget.onOpenMemberDetail != null && userId != null) || isDue
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (isDue)
                    GradientButton(
                      label: 'Run due reminders',
                      icon: Icons.play_arrow_rounded,
                      expanded: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _openRunEngineSheet(preselectedType: type);
                      },
                    ),
                  if (widget.onOpenMemberDetail != null && userId != null)
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        widget.onOpenMemberDetail!({
                          ...user,
                          'id': userId,
                          'member_id': userId,
                        });
                      },
                      icon: const Icon(Icons.person_outline_rounded),
                      label: const Text('Open member profile'),
                    ),
                ],
              )
            : null,
      ),
    );
  }

  String _typeLabel(String key) =>
      _availableTypes[key] ?? _humanizeKey(key);

  String _statusLabel(String raw) => switch (raw.toLowerCase()) {
    'sent' => 'Sent',
    'failed' => 'Failed',
    'pending' => 'Pending',
    _ => _humanizeKey(raw),
  };

  Color _statusColor(String raw) => switch (raw.toLowerCase()) {
    'sent' => AppColors.success,
    'failed' => AppColors.error,
    'pending' => AppColors.warning,
    _ => AppColors.info,
  };

  bool _isDuePending(Map<String, dynamic> item) {
    final status = (_rText(item['status']) ?? 'pending').toLowerCase();
    if (status != 'pending') return false;
    final scheduledRaw = _rText(item['scheduled_for']);
    if (scheduledRaw == null) return false;
    final scheduled = tryParseIndiaDate(scheduledRaw);
    if (scheduled == null) return false;
    return !inIndia(scheduled).isAfter(indiaNow());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final pendingCount =
        _pendingCount ??
        _items
            .where((item) => (_rText(item['status']) ?? '') == 'pending')
            .length;
    final sentCount =
        _sentCount ??
        _items.where((item) => (_rText(item['status']) ?? '') == 'sent').length;
    final totalCount =
        (_pendingCount != null && _sentCount != null)
            ? (_pendingCount! + _sentCount!)
            : (_totalCount ?? _items.length);

    final hasFilters =
        _selectedType != null || _searchController.text.trim().isNotEmpty;

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            TeamRosterSummary(
              metrics: {
                'Pending': pendingCount,
                'Sent': sentCount,
                'Total': totalCount,
              },
            ),
            const Divider(height: 1, color: AppColors.stroke),
            const SizedBox(height: 12),
            GradientButton(
              label: 'Run due reminders',
              icon: Icons.play_arrow_rounded,
              expanded: true,
              onPressed: _loading ? null : () => _openRunEngineSheet(),
            ),
            const SizedBox(height: 12),
            AtlasPillTabBar(
              surface: AppColors.surfaceOverlay,
              borderColor: AppColors.stroke,
              expand: true,
              children: [
                AtlasPillTab(
                  label: 'All',
                  icon: Icons.notifications_none_rounded,
                  active: _selectedTab == _ReminderStatusTab.all,
                  compact: true,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () {
                    if (_selectedTab == _ReminderStatusTab.all) return;
                    setState(() => _selectedTab = _ReminderStatusTab.all);
                    _load();
                  },
                ),
                AtlasPillTab(
                  label: 'Pending',
                  icon: Icons.schedule_rounded,
                  active: _selectedTab == _ReminderStatusTab.pending,
                  compact: true,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () {
                    if (_selectedTab == _ReminderStatusTab.pending) return;
                    setState(() => _selectedTab = _ReminderStatusTab.pending);
                    _load();
                  },
                ),
                AtlasPillTab(
                  label: 'Sent',
                  icon: Icons.check_circle_outline_rounded,
                  active: _selectedTab == _ReminderStatusTab.sent,
                  compact: true,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () {
                    if (_selectedTab == _ReminderStatusTab.sent) return;
                    setState(() => _selectedTab = _ReminderStatusTab.sent);
                    _load();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: 'Search member, title, or message…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _searchController.clear();
                                _load();
                              },
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AdminHeaderActionButton(
                  icon: Icons.tune_rounded,
                  tooltip: 'Filter reminders',
                  count: _selectedType != null ? 1 : 0,
                  onTap: _openFilterSheet,
                ),
              ],
            ),
            if (_selectedType != null) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InputChip(
                    label: Text('Type: ${_typeLabel(_selectedType!)}'),
                    onDeleted: () {
                      setState(() => _selectedType = null);
                      _load();
                    },
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() => _selectedType = null);
                      _load();
                    },
                    child: const Text('Clear'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            if (_loading && _items.isEmpty)
              const LoadingState(label: 'Loading scheduled reminders...')
            else if (_error != null && _items.isEmpty)
              ErrorState(message: _error!, onRetry: () => _load())
            else if (_items.isEmpty)
              EmptyState(
                title: hasFilters
                    ? 'No matching reminders'
                    : 'No scheduled reminders',
                message: hasFilters
                    ? 'Try clearing your search or reminder type filter.'
                    : 'Automated expiry, payment, and workout reminders will appear here.',
                icon: Icons.alarm_off_rounded,
                action: hasFilters
                    ? OutlinedButton(
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _selectedType = null);
                          _load();
                        },
                        child: const Text('Clear filters'),
                      )
                    : null,
              )
            else ...[
              for (final item in _items) _buildReminderCard(theme, item),
              if (_loadingMore)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_hasMore)
                Center(
                  child: OutlinedButton(
                    onPressed: () => _load(more: true),
                    child: const Text('Load more'),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReminderCard(TextTheme theme, Map<String, dynamic> item) {
    final user = _rMap(item['user']);
    final userId = attendanceRecordId(item['user_id'] ?? user['id']);
    final branch = _rMap(item['branch']);
    final membership = _rMap(item['membership']);
    final plan = _rMap(membership['membership_plan']);
    final type = _rText(item['type']) ?? 'reminder';
    final typeLabel = _typeLabel(type);
    final status = _rText(item['status']) ?? 'pending';
    final isSent = status.toLowerCase() == 'sent';
    final isDue = _isDuePending(item);
    final recipientName = _rText(user['name']) ?? 'Member';
    final branchName = _rText(branch['name']);
    final planName = _rText(plan['name']);
    final title = _rText(item['title']) ?? typeLabel;
    final body = _rText(item['body']) ?? _rText(item['message']) ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: title,
        subtitle: [
          recipientName,
          if (branchName != null) branchName,
        ].join(' · '),
        icon: _typeIcon(type),
        leading: user.isNotEmpty
            ? AttendanceMemberAvatar(member: user, name: recipientName)
            : AttendanceEntryIcon(icon: _typeIcon(type)),
        badge: StatusBadge(
          label: _statusLabel(status),
          color: _statusColor(status),
        ),
        onTap: () => _openDetailSheet(item),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _reminderMetric(
                    theme,
                    'Scheduled for',
                    prettyDateTime(item['scheduled_for']),
                    subtitle: status.toLowerCase() == 'pending'
                        ? (isDue ? 'Due now' : 'Upcoming')
                        : null,
                  ),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _reminderMetric(
                    theme,
                    isSent ? 'Sent at' : 'Type',
                    isSent ? prettyDateTime(item['sent_at']) : typeLabel,
                    subtitle: isSent ? typeLabel : planName,
                  ),
                ],
              ),
            ),
            if (planName != null || body.isNotEmpty) ...[
              const Divider(height: 16, color: AppColors.stroke),
              if (planName != null) ...[
                Text('Plan: $planName', style: theme.bodySmall),
                if (body.isNotEmpty) const SizedBox(height: 4),
              ],
              if (body.isNotEmpty)
                Text(
                  body,
                  style: theme.bodySmall,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ],
        ),
        actions: Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            runSpacing: 4,
            children: [
              if (widget.onOpenMemberDetail != null && userId != null)
                TextButton.icon(
                  onPressed: () => widget.onOpenMemberDetail!({
                    ...user,
                    'id': userId,
                    'member_id': userId,
                  }),
                  icon: const Icon(Icons.person_outline_rounded, size: 18),
                  label: const Text('Member'),
                ),
              TextButton.icon(
                onPressed: () => _openDetailSheet(item),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('View details'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reminderMetric(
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

class _ChoiceOptionTile extends StatelessWidget {
  const _ChoiceOptionTile({
    required this.icon,
    required this.label,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                icon,
                size: 18,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(label, style: theme.titleSmall),
                    if (subtitle != null)
                      Text(subtitle!, style: theme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 18,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(label, style: theme.bodySmall),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            style: theme.titleSmall,
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }
}

IconData _typeIcon(String type) => switch (type) {
  'membership_expiry' => Icons.event_busy_outlined,
  'payment_due' => Icons.payments_outlined,
  'custom_due' => Icons.receipt_long_outlined,
  'attendance_inactivity' => Icons.person_off_outlined,
  'workout_reminder' => Icons.fitness_center_rounded,
  'missed_workout_follow_up' => Icons.history_toggle_off_rounded,
  'workout_streak' => Icons.local_fire_department_outlined,
  _ => Icons.alarm_rounded,
};

Map<String, dynamic> _rMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

String? _rText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _humanizeKey(String raw) {
  final words = raw
      .replaceAll('_', ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}');
  return words.isEmpty ? 'Reminder' : words.join(' ');
}
