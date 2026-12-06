import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

class AttendanceCorrectionsView extends StatefulWidget {
  const AttendanceCorrectionsView({
    super.key,
    required this.appUser,
    required this.repository,
    this.selectedBranchId,
    this.branchId,
    this.members = const [],
    this.onChanged,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final int? selectedBranchId;
  final int? branchId;
  final List<Map<String, dynamic>> members;
  final VoidCallback? onChanged;

  @override
  State<AttendanceCorrectionsView> createState() =>
      _AttendanceCorrectionsViewState();
}

class AttendanceCorrectionsTab extends AttendanceCorrectionsView {
  const AttendanceCorrectionsTab({
    super.key,
    required super.appUser,
    required super.repository,
    super.selectedBranchId,
    super.branchId,
    super.members = const [],
    super.onChanged,
  });
}

class _AttendanceCorrectionsViewState extends State<AttendanceCorrectionsView> {
  String? _status;
  int _page = 1;
  int _lastPage = 1;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  int? get _effectiveBranchId => widget.selectedBranchId ?? widget.branchId;

  bool get _canManageAttendance =>
      widget.appUser.activeRole == 'platform_admin' ||
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'branch_manager' ||
      widget.appUser.hasAnyPermission(const [
        'attendance.manage',
        'manage_attendance',
      ]);

  bool get _canReview => _canManageAttendance;

  int? _asInt(Object? raw) {
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '');
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AttendanceCorrectionsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldBranch = oldWidget.selectedBranchId ?? oldWidget.branchId;
    final newBranch = widget.selectedBranchId ?? widget.branchId;
    if (oldBranch != newBranch) {
      _page = 1;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.fetchAttendanceCorrections(
        page: _page,
        status: _status,
        branchId: _effectiveBranchId,
      );
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _page = result.currentPage;
        _lastPage = result.lastPage;
      });
    } catch (error) {
      if (mounted) setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateSheet() async {
    var members = widget.members;
    var loadingMembers = members.isEmpty;

    final formKey = GlobalKey<FormState>();
    int? selectedMemberId = _asInt(members.firstOrNull?['id']);
    final manualMemberIdController = TextEditingController();
    final checkInController = TextEditingController(
      text: DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now()),
    );
    final reasonController = TextEditingController();
    var saving = false;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        var fetched = !loadingMembers;
        return DisposableControllerScope(
          controllers: [
            manualMemberIdController,
            checkInController,
            reasonController,
          ],
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              if (!fetched) {
                fetched = true;
                widget.repository
                    .fetchCollection(
                      '/gym/members',
                      perPage: 100,
                      queryParameters: {
                        'branch_id': _effectiveBranchId,
                      },
                    )
                    .then((page) {
                      if (!context.mounted) return;
                      setSheetState(() {
                        members = page.items;
                        selectedMemberId ??= _asInt(members.firstOrNull?['id']);
                        loadingMembers = false;
                      });
                    })
                    .catchError((_) {
                      if (!context.mounted) return;
                      setSheetState(() => loadingMembers = false);
                    });
              }

              return FitModalSurface(
                title: 'New Correction Request',
                subtitle:
                    'Submit a missed or backdated member check-in for review.',
                icon: Icons.edit_calendar_rounded,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                  ),
                  child: SingleChildScrollView(
                    child: Form(
                      key: formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (loadingMembers)
                            const Padding(
                              padding: EdgeInsets.only(bottom: AppSpacing.sm),
                              child: LinearProgressIndicator(minHeight: 2),
                            ),
                          if (members.isNotEmpty)
                            DropdownButtonFormField<int>(
                              initialValue: members.any(
                                    (m) => _asInt(m['id']) == selectedMemberId,
                                  )
                                  ? selectedMemberId
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Member *',
                              ),
                              items: members
                                  .map((member) {
                                    final id = _asInt(member['id']);
                                    if (id == null) return null;
                                    final label = [
                                      member['name']?.toString() ??
                                          'Member #$id',
                                      if ((member['phone']?.toString() ?? '')
                                          .trim()
                                          .isNotEmpty)
                                        member['phone'].toString(),
                                    ].join(' · ');
                                    return DropdownMenuItem<int>(
                                      value: id,
                                      child: Text(label),
                                    );
                                  })
                                  .whereType<DropdownMenuItem<int>>()
                                  .toList(),
                              validator: (value) =>
                                  value == null ? 'Select a member' : null,
                              onChanged: (value) =>
                                  setSheetState(() => selectedMemberId = value),
                            )
                          else
                            TextFormField(
                              controller: manualMemberIdController,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Member ID *',
                              ),
                              validator: (value) =>
                                  int.tryParse(value?.trim() ?? '') == null
                                  ? 'Enter a valid member ID'
                                  : null,
                            ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: checkInController,
                            readOnly: true,
                            onTap: () async {
                              final now = DateTime.now();
                              final parsed = DateTime.tryParse(
                                checkInController.text.trim().replaceFirst(
                                  ' ',
                                  'T',
                                ),
                              );
                              final initial =
                                  parsed != null && !parsed.isAfter(now)
                                  ? parsed
                                  : now;
                              final date = await showDatePicker(
                                context: context,
                                initialDate: initial,
                                firstDate: now.subtract(
                                  const Duration(days: 365),
                                ),
                                lastDate: now,
                              );
                              if (date == null || !context.mounted) return;
                              final time = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay.fromDateTime(
                                  parsed ?? now,
                                ),
                              );
                              if (time == null || !context.mounted) return;
                              final combined = DateTime(
                                date.year,
                                date.month,
                                date.day,
                                time.hour,
                                time.minute,
                              );
                              setSheetState(() {
                                checkInController.text = DateFormat(
                                  'yyyy-MM-dd HH:mm',
                                ).format(combined);
                              });
                            },
                            decoration: InputDecoration(
                              labelText: 'Requested check-in (YYYY-MM-DD HH:mm) *',
                              suffixIcon: IconButton(
                                tooltip: 'Pick date & time',
                                icon: const Icon(Icons.schedule_rounded),
                                onPressed: () async {
                                  final now = DateTime.now();
                                  final parsed = DateTime.tryParse(
                                    checkInController.text.trim().replaceFirst(
                                      ' ',
                                      'T',
                                    ),
                                  );
                                  final initial =
                                      parsed != null && !parsed.isAfter(now)
                                      ? parsed
                                      : now;
                                  final date = await showDatePicker(
                                    context: context,
                                    initialDate: initial,
                                    firstDate: now.subtract(
                                      const Duration(days: 365),
                                    ),
                                    lastDate: now,
                                  );
                                  if (date == null || !context.mounted) return;
                                  final time = await showTimePicker(
                                    context: context,
                                    initialTime: TimeOfDay.fromDateTime(
                                      parsed ?? now,
                                    ),
                                  );
                                  if (time == null || !context.mounted) return;
                                  final combined = DateTime(
                                    date.year,
                                    date.month,
                                    date.day,
                                    time.hour,
                                    time.minute,
                                  );
                                  setSheetState(() {
                                    checkInController.text = DateFormat(
                                      'yyyy-MM-dd HH:mm',
                                    ).format(combined);
                                  });
                                },
                              ),
                            ),
                            validator: (value) =>
                                (value?.trim().isEmpty ?? true)
                                ? 'Enter requested check-in date and time'
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          TextFormField(
                            controller: reasonController,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText: 'Reason *',
                              hintText:
                                  'Explain why the check-in was missed or needs adjustment',
                            ),
                            validator: (value) =>
                                (value?.trim().length ?? 0) < 3
                                ? 'Provide a clear reason'
                                : null,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          GradientButton(
                            label: saving
                                ? 'Submitting...'
                                : 'Submit Correction Request',
                            icon: Icons.send_rounded,
                            loading: saving,
                            expanded: true,
                            onPressed: saving
                                ? null
                                : () async {
                                    if (!formKey.currentState!.validate()) {
                                      return;
                                    }
                                    final memberId =
                                        selectedMemberId ??
                                        int.tryParse(
                                          manualMemberIdController.text.trim(),
                                        );
                                    if (memberId == null) return;
                                    setSheetState(() => saving = true);
                                    try {
                                      await widget.repository
                                          .createAttendanceCorrection({
                                            'member_id': memberId,
                                            if (_effectiveBranchId != null)
                                              'branch_id': _effectiveBranchId,
                                            'requested_check_in_at':
                                                checkInController.text.trim(),
                                            'reason': reasonController.text
                                                .trim(),
                                          });
                                      if (context.mounted) {
                                        Navigator.of(context).pop(true);
                                      }
                                    } catch (error) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              userFacingError(error),
                                            ),
                                          ),
                                        );
                                        setSheetState(() => saving = false);
                                      }
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
    if (created == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Attendance correction submitted.')),
      );
      widget.onChanged?.call();
      await _load();
    }
  }

  Future<void> _reviewItem(
    Map<String, dynamic> item, {
    required bool approve,
  }) async {
    final id = _asInt(item['id']);
    if (id == null || _busy) return;

    final notesController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [notesController],
        child: FitModalSurface(
          title: approve
              ? 'Approve Correction Request'
              : 'Reject Correction Request',
          subtitle: approve
              ? 'Approving creates or updates the member attendance log.'
              : 'Provide review notes explaining why this request is rejected.',
          icon: approve
              ? Icons.check_circle_outline_rounded
              : Icons.cancel_outlined,
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: notesController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    labelText: approve
                        ? 'Reviewer notes (optional)'
                        : 'Rejection notes *',
                  ),
                  validator: approve
                      ? null
                      : (value) => (value?.trim().isEmpty ?? true)
                            ? 'Enter a reason for rejection'
                            : null,
                ),
                const SizedBox(height: AppSpacing.lg),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: GradientButton(
                        label: approve ? 'Approve' : 'Reject',
                        onPressed: () {
                          if (!formKey.currentState!.validate()) return;
                          Navigator.of(sheetContext).pop(true);
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final notes = notesController.text.trim();
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      if (approve) {
        await widget.repository.approveAttendanceCorrection(
          id,
          notes: notes.isEmpty ? null : notes,
        );
      } else {
        await widget.repository.rejectAttendanceCorrection(
          id,
          notes: notes.isEmpty ? null : notes,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            approve
                ? 'Attendance correction approved.'
                : 'Attendance correction rejected.',
          ),
        ),
      );
      widget.onChanged?.call();
      await _load();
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

  @override
  Widget build(BuildContext context) {
    const filters = <(String?, String)>[
      (null, 'All'),
      ('pending', 'Pending'),
      ('approved', 'Approved'),
      ('rejected', 'Rejected'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounded = constraints.hasBoundedHeight;
        return ListView(
          shrinkWrap: !bounded,
          physics: bounded ? null : const NeverScrollableScrollPhysics(),
          children: [
            PremiumCard(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: filters
                        .map(
                          (filter) => ChoiceChip(
                            label: Text(filter.$2),
                            selected: _status == filter.$1,
                            onSelected: _loading
                                ? null
                                : (_) {
                                    setState(() {
                                      _status = filter.$1;
                                      _page = 1;
                                    });
                                    _load();
                                  },
                          ),
                        )
                        .toList(),
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      IconButton(
                        tooltip: 'Refresh',
                        onPressed: _loading || _busy ? null : _load,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                      if (_canManageAttendance)
                        GradientButton(
                          label: 'New Correction Request',
                          icon: Icons.add_rounded,
                          onPressed: _busy ? null : _openCreateSheet,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            if (_loading)
              const SizedBox(
                height: 360,
                child: LoadingState(
                  label: 'Loading attendance correction requests...',
                ),
              )
            else if (_error != null)
              ErrorState(message: _error!, onRetry: _load)
            else if (_items.isEmpty)
              EmptyState(
                title: 'No correction requests',
                message:
                    'Missed check-in requests and backdated attendance reviews will appear here.',
                icon: Icons.fact_check_outlined,
                action: _canManageAttendance
                    ? GradientButton(
                        label: 'New Correction Request',
                        icon: Icons.add_rounded,
                        onPressed: _openCreateSheet,
                      )
                    : null,
              )
            else ...[
              ..._items.map((item) => _buildCard(context, item)),
              if (_lastPage > 1)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      OutlinedButton(
                        onPressed: _page > 1 && !_loading
                            ? () {
                                setState(() => _page -= 1);
                                _load();
                              }
                            : null,
                        child: const Text('Previous'),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                        child: Text('$_page / $_lastPage'),
                      ),
                      OutlinedButton(
                        onPressed: _page < _lastPage && !_loading
                            ? () {
                                setState(() => _page += 1);
                                _load();
                              }
                            : null,
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, Map<String, dynamic> item) {
    final memberMap = item['member'] as Map?;
    final reviewerMap =
        item['reviewed_by_user'] as Map? ?? item['reviewer'] as Map?;
    final memberName =
        item['member_name']?.toString() ??
        memberMap?['name']?.toString() ??
        'Member #${item['member_id'] ?? '--'}';
    final requestedTime = prettyDateTime(
      item['requested_check_in_at'] ?? item['check_in_at'],
    );
    final reason = item['reason']?.toString() ?? '';
    final status = (item['status']?.toString() ?? 'pending').toLowerCase();
    final reviewNotes =
        (item['review_notes'] ?? item['reviewer_notes'] ?? item['notes'] ?? '')
            .toString()
            .trim();
    final reviewerName =
        item['reviewer_name']?.toString() ?? reviewerMap?['name']?.toString();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: PremiumCard(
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
                        memberName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Requested check-in: $requestedTime',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                StatusBadge(label: status),
              ],
            ),
            if (reason.trim().isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(reason, style: Theme.of(context).textTheme.bodyMedium),
            ],
            if (reviewNotes.isNotEmpty || reviewerName != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.xs),
                decoration: BoxDecoration(
                  color: AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.stroke),
                ),
                child: Text(
                  [
                    if (reviewerName != null) 'Reviewed by $reviewerName',
                    if (reviewNotes.isNotEmpty) reviewNotes,
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
            if (status == 'pending' && _canReview) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _reviewItem(item, approve: true),
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Approve'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _reviewItem(item, approve: false),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppColors.error,
                    ),
                    label: const Text(
                      'Reject',
                      style: TextStyle(color: AppColors.error),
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
}
