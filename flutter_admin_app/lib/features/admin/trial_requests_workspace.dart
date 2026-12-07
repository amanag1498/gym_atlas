import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'team_roster_summary.dart';

Map<String, dynamic> _trialMap(Object? value) =>
    Map<String, dynamic>.from(value as Map? ?? const {});

int? _trialInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String? _trialText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

bool _isTrialPermissionDenied(Object? error) {
  final text = error?.toString().toLowerCase() ?? '';
  return text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('unauthorized');
}

String _trialTitleCase(String value) {
  final cleaned = value.trim().replaceAll('_', ' ');
  if (cleaned.isEmpty) return '';
  return cleaned
      .split(RegExp(r'\s+'))
      .map(
        (word) => word.isEmpty
            ? ''
            : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}',
      )
      .join(' ');
}

String _formatTrialDate(Object? value) {
  final raw = _trialText(value);
  if (raw == null) return 'Flexible';
  final parsed = tryParseIndiaDate(raw);
  if (parsed == null) return raw;
  return DateFormat('dd MMM yyyy').format(inIndia(parsed));
}

enum _TrialStageTab { pending, scheduled, all }

enum _TrialCardAction { details, assignTrainer, complete, convert, reject, viewMember }

class GymTrialRequestsWorkspace extends StatefulWidget {
  const GymTrialRequestsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    required this.onOpenMemberDetail,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<GymTrialRequestsWorkspace> createState() =>
      _GymTrialRequestsWorkspaceState();
}

class _GymTrialRequestsWorkspaceState extends State<GymTrialRequestsWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  List<Map<String, dynamic>> _trials = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _trainers = const [];

  bool _loading = true;
  bool _loadingMore = false;
  bool _busy = false;
  String? _error;
  String? _actionMessage;
  bool _actionIsError = false;

  _TrialStageTab _selectedTab = _TrialStageTab.pending;
  String _statusFilter = '';
  int? _branchId;
  int? _trainerId;
  bool _unassignedOnly = false;
  int _page = 1;
  int _lastPage = 1;

  bool get _hasMore => _page < _lastPage;

  bool get _hasExtraFilters =>
      _statusFilter.isNotEmpty ||
      _branchId != null ||
      _trainerId != null ||
      _unassignedOnly;

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _loadInitial();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        widget.repository.fetchGymTrialRequests(
          page: 1,
          perPage: 100,
          queryParameters: {if (_branchId != null) 'branch_id': _branchId},
        ),
      ]);
      if (!mounted) return;
      final branches = results[0].items;
      final trainers = results[1].items;
      final trialsPage = results[2];

      setState(() {
        _branches = branches;
        _trainers = trainers;
        if (_branchId != null &&
            !branches.any((b) => _trialInt(b['id']) == _branchId)) {
          _branchId = null;
        }
        if (_trainerId != null &&
            !trainers.any((t) => _trialInt(t['id']) == _trainerId)) {
          _trainerId = null;
        }
        _trials = trialsPage.items;
        _page = trialsPage.currentPage;
        _lastPage = trialsPage.lastPage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadTrials({bool reset = true}) async {
    if (!reset && (_loading || _loadingMore || !_hasMore)) return;
    final nextPage = reset ? 1 : _page + 1;
    setState(() {
      if (reset) {
        _loading = true;
        _error = null;
      } else {
        _loadingMore = true;
      }
    });
    try {
      final response = await widget.repository.fetchGymTrialRequests(
        page: nextPage,
        perPage: 100,
        queryParameters: {if (_branchId != null) 'branch_id': _branchId},
      );
      if (!mounted) return;
      setState(() {
        _trials = reset ? response.items : [..._trials, ...response.items];
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (error) {
      if (!mounted) return;
      if (reset) {
        setState(() => _error = userFacingError(error));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  List<Map<String, dynamic>> _filteredTrials() {
    final query = _searchController.text.trim().toLowerCase();
    return _trials.where((trial) {
      final status = (trial['status']?.toString() ?? 'pending').toLowerCase();
      switch (_selectedTab) {
        case _TrialStageTab.pending:
          if (status != 'pending') return false;
        case _TrialStageTab.scheduled:
          if (status != 'accepted' && status != 'completed') return false;
        case _TrialStageTab.all:
          break;
      }

      if (_statusFilter.isNotEmpty && status != _statusFilter) {
        return false;
      }

      if (_branchId != null) {
        final branchMap = _trialMap(trial['branch']);
        final itemBranchId =
            _trialInt(trial['branch_id']) ?? _trialInt(branchMap['id']);
        if (itemBranchId != _branchId) return false;
      }

      final trainerMap = _trialMap(trial['assigned_trainer']);
      final assignedTrainerId =
          _trialInt(trial['assigned_trainer_id']) ?? _trialInt(trainerMap['id']);
      if (_unassignedOnly && assignedTrainerId != null) return false;
      if (_trainerId != null && assignedTrainerId != _trainerId) return false;

      if (query.isNotEmpty) {
        final branchMap = _trialMap(trial['branch']);
        final haystack = [
          _trialText(trial['name']),
          _trialText(trial['email']),
          _trialText(trial['phone']),
          _trialText(branchMap['name']),
          _trialText(trainerMap['name']),
          _trialText(trial['notes']),
        ].whereType<String>().join(' ').toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _confirmAndRunStatus(
    Map<String, dynamic> trial,
    String action,
  ) async {
    final trialId = _trialInt(trial['id']);
    if (trialId == null || _busy) return;
    final actionLabel = switch (action) {
      'accept' => 'Accept',
      'reject' => 'Decline',
      'complete' => 'Mark Completed',
      _ => _trialTitleCase(action),
    };
    final leadName = _trialText(trial['name']) ?? 'this lead';
    final isDestructive = action == 'reject';

    final notesController = TextEditingController();
    String? notes;
    try {
      notes = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('$actionLabel trial request?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                switch (action) {
                  'accept' => 'Confirm and schedule the gym trial for $leadName.',
                  'reject' => 'Decline the trial request from $leadName.',
                  'complete' =>
                    'Mark the trial session for $leadName as completed.',
                  _ => '$actionLabel trial request for $leadName?',
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: notesController,
                minLines: 2,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Add desk follow-up or schedule notes',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: isDestructive
                  ? FilledButton.styleFrom(backgroundColor: AppColors.error)
                  : null,
              onPressed: () =>
                  Navigator.of(dialogContext).pop(notesController.text.trim()),
              child: Text(actionLabel),
            ),
          ],
        ),
      );
    } finally {
      notesController.dispose();
    }
    if (notes == null || !mounted) return;

    setState(() {
      _busy = true;
      _actionMessage = null;
      _actionIsError = false;
    });
    try {
      final trimmedNotes = notes.isEmpty ? null : notes;
      switch (action) {
        case 'accept':
          await widget.repository.acceptGymTrialRequest(
            trialId,
            notes: trimmedNotes,
          );
        case 'reject':
          await widget.repository.rejectGymTrialRequest(
            trialId,
            notes: trimmedNotes,
          );
        case 'complete':
          await widget.repository.completeGymTrialRequest(
            trialId,
            notes: trimmedNotes,
          );
      }
      if (!mounted) return;
      final successMsg = switch (action) {
        'accept' => 'Trial request accepted.',
        'reject' => 'Trial request declined.',
        'complete' => 'Trial session marked completed.',
        _ => 'Trial request updated.',
      };
      setState(() {
        _actionMessage = successMsg;
        _actionIsError = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(successMsg)));
      await _loadTrials(reset: true);
    } catch (error) {
      if (!mounted) return;
      final msg = userFacingError(error);
      setState(() {
        _actionMessage = msg;
        _actionIsError = true;
      });
      ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openLinkedMember(Map<String, dynamic> trial) async {
    final member = _trialMap(trial['member']);
    final memberId =
        _trialInt(trial['member_id']) ?? _trialInt(member['id']);
    if (memberId == null) return;
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name': member['name'] ?? trial['name'] ?? 'Member',
      'email': member['email'] ?? trial['email'] ?? '',
      'phone': member['phone'] ?? trial['phone'] ?? '',
    });
  }

  Future<void> _showAssignTrainerSheet(Map<String, dynamic> trial) async {
    final trialId = _trialInt(trial['id']);
    if (trialId == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _TrialAssignTrainerSheet(
        trial: trial,
        trainers: _trainers,
        repository: widget.repository,
      ),
    );
    if (saved != true || !mounted) return;
    const msg = 'Trainer assignment updated.';
    setState(() {
      _actionMessage = msg;
      _actionIsError = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(msg)));
    await _loadTrials(reset: true);
  }

  Future<void> _showConvertSheet(Map<String, dynamic> trial) async {
    final trialId = _trialInt(trial['id']);
    if (trialId == null) return;
    final convertedMemberName = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _TrialConvertSheet(
        trial: trial,
        branches: _branches,
        trainers: _trainers,
        repository: widget.repository,
      ),
    );
    if (convertedMemberName == null || !mounted) return;
    final msg = convertedMemberName.isNotEmpty
        ? 'Converted $convertedMemberName to gym member.'
        : 'Trial lead converted to gym member.';
    setState(() {
      _actionMessage = msg;
      _actionIsError = false;
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
    await _loadTrials(reset: true);
  }

  Future<void> _showTrialDetail(Map<String, dynamic> trial) async {
    final trialId = _trialInt(trial['id']);
    if (trialId == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _TrialDetailSheet(
        trial: trial,
        repository: widget.repository,
        onAccept: (detail) => _confirmAndRunStatus(detail, 'accept'),
        onReject: (detail) => _confirmAndRunStatus(detail, 'reject'),
        onComplete: (detail) => _confirmAndRunStatus(detail, 'complete'),
        onAssignTrainer: _showAssignTrainerSheet,
        onConvert: _showConvertSheet,
        onViewMember: _openLinkedMember,
      ),
    );
  }

  Future<void> _openFilters() async {
    var statusFilter = _statusFilter;
    var branchFilter =
        _branchId == null || _branches.any((b) => _trialInt(b['id']) == _branchId)
        ? _branchId
        : null;
    // trainerChoice: 0 = all trainers, -1 = unassigned only, >0 = specific trainer ID
    var trainerChoice = _unassignedOnly
        ? -1
        : (_trainerId != null &&
                  _trainers.any((t) => _trialInt(t['id']) == _trainerId)
              ? _trainerId!
              : 0);

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.surfaceSoft,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, updateSheet) {
          final theme = Theme.of(sheetContext).textTheme;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  14,
                  20,
                  20 + MediaQuery.viewInsetsOf(sheetContext).bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.strokeStrong.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Trial filters',
                            style: theme.headlineSmall,
                          ),
                        ),
                        const AdminSheetCloseButton(
                          tooltip: 'Close trial filters',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Filter leads by pipeline stage, branch, or assigned trainer.',
                      style: theme.bodyMedium,
                    ),
                    const SizedBox(height: 20),
                    DropdownButtonFormField<String>(
                      initialValue: statusFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Stage / status',
                        prefixIcon: Icon(Icons.flag_outlined),
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: '',
                          child: Text('All statuses'),
                        ),
                        DropdownMenuItem(
                          value: 'pending',
                          child: Text('Pending'),
                        ),
                        DropdownMenuItem(
                          value: 'accepted',
                          child: Text('Accepted'),
                        ),
                        DropdownMenuItem(
                          value: 'completed',
                          child: Text('Completed'),
                        ),
                        DropdownMenuItem(
                          value: 'converted',
                          child: Text('Converted'),
                        ),
                        DropdownMenuItem(
                          value: 'rejected',
                          child: Text('Declined / Rejected'),
                        ),
                      ],
                      onChanged: (value) =>
                          updateSheet(() => statusFilter = value ?? ''),
                    ),
                    if (_branches.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      DropdownButtonFormField<int>(
                        initialValue: branchFilter ?? 0,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Branch',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('All branches'),
                          ),
                          for (final branch in _branches)
                            if (_trialInt(branch['id']) != null)
                              DropdownMenuItem(
                                value: _trialInt(branch['id'])!,
                                child: Text(
                                  branch['name']?.toString() ?? 'Branch',
                                ),
                              ),
                        ],
                        onChanged: (value) => updateSheet(
                          () => branchFilter = value == 0 ? null : value,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int>(
                      initialValue: trainerChoice,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Trainer assignment',
                        prefixIcon: Icon(Icons.fitness_center_rounded),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 0,
                          child: Text('All trainers'),
                        ),
                        const DropdownMenuItem(
                          value: -1,
                          child: Text('Unassigned leads'),
                        ),
                        for (final trainer in _trainers)
                          if (_trialInt(trainer['id']) != null)
                            DropdownMenuItem(
                              value: _trialInt(trainer['id'])!,
                              child: Text(
                                trainer['name']?.toString() ?? 'Trainer',
                              ),
                            ),
                      ],
                      onChanged: (value) =>
                          updateSheet(() => trainerChoice = value ?? 0),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () => Navigator.pop(sheetContext, false),
                            child: const Text(
                              'Clear filters',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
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
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || applied == null) return;

    final nextBranchId = applied ? branchFilter : null;
    final nextStatus = applied ? statusFilter : '';
    final nextUnassigned = applied && trainerChoice == -1;
    final nextTrainerId = applied && trainerChoice > 0 ? trainerChoice : null;
    final branchChanged = nextBranchId != _branchId;

    var nextTab = _selectedTab;
    if (nextStatus == 'pending') {
      nextTab = _TrialStageTab.pending;
    } else if (nextStatus == 'accepted' || nextStatus == 'completed') {
      nextTab = _TrialStageTab.scheduled;
    } else if (nextStatus == 'converted' || nextStatus == 'rejected') {
      nextTab = _TrialStageTab.all;
    }

    setState(() {
      _statusFilter = nextStatus;
      _branchId = nextBranchId;
      _unassignedOnly = nextUnassigned;
      _trainerId = nextTrainerId;
      _selectedTab = nextTab;
    });

    if (branchChanged) {
      await _loadTrials(reset: true);
    }
  }

  Widget _buildOverview(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final waiting = _loading && _trials.isEmpty;
    final pendingCount = waiting
        ? null
        : _trials
              .where(
                (t) =>
                    (t['status']?.toString() ?? 'pending').toLowerCase() ==
                    'pending',
              )
              .length;
    final scheduledCount = waiting
        ? null
        : _trials.where((t) {
            final s = (t['status']?.toString() ?? '').toLowerCase();
            return s == 'accepted' || s == 'completed';
          }).length;
    final convertedCount = waiting
        ? null
        : _trials
              .where(
                (t) => (t['status']?.toString() ?? '').toLowerCase() == 'converted',
              )
              .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TeamRosterSummary(
          metrics: {
            'Pending': pendingCount,
            'Scheduled': scheduledCount,
            'Converted': convertedCount,
          },
        ),
        const Divider(height: 1, color: AppColors.stroke),
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            _buildTab(
              _TrialStageTab.pending,
              'Pending',
              Icons.hourglass_top_rounded,
            ),
            _buildTab(
              _TrialStageTab.scheduled,
              'Scheduled',
              Icons.event_available_rounded,
            ),
            _buildTab(
              _TrialStageTab.all,
              'All',
              Icons.layers_outlined,
            ),
          ],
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
      ],
    );
  }

  AtlasPillTab _buildTab(_TrialStageTab tab, String label, IconData icon) {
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
        setState(() {
          _selectedTab = tab;
          if (tab == _TrialStageTab.pending &&
              _statusFilter.isNotEmpty &&
              _statusFilter != 'pending') {
            _statusFilter = '';
          } else if (tab == _TrialStageTab.scheduled &&
              _statusFilter.isNotEmpty &&
              _statusFilter != 'accepted' &&
              _statusFilter != 'completed') {
            _statusFilter = '';
          }
        });
      },
    );
  }

  Widget _buildSearchBar() {
    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _searchController,
            builder: (context, value, _) => TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search lead name, email, or phone',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: value.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        AdminHeaderActionButton(
          icon: _hasExtraFilters
              ? Icons.filter_alt_rounded
              : Icons.tune_rounded,
          tooltip: _hasExtraFilters ? 'Trial filters applied' : 'Trial filters',
          onTap: _openFilters,
        ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context, {required bool filtering}) {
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
            child: const Icon(
              Icons.flag_outlined,
              size: 21,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            filtering ? 'No matching trial requests' : 'No trial requests yet',
            style: Theme.of(context).textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            filtering
                ? 'Try adjusting your search, pipeline tab, or filter.'
                : 'New gym trial inquiries from walk-ins and public listings appear here.',
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isTrialPermissionDenied(_error)) {
      return const EmptyState(
        title: 'Permission denied',
        message:
            'The current role needs trial request access to view and manage this lead pipeline.',
        icon: Icons.lock_outline_rounded,
      );
    }

    final visibleItems = _filteredTrials();
    final filtering =
        _searchController.text.trim().isNotEmpty ||
        _selectedTab != _TrialStageTab.pending ||
        _hasExtraFilters;
    final sectionTitle = switch (_selectedTab) {
      _TrialStageTab.pending => 'Pending requests',
      _TrialStageTab.scheduled => 'Scheduled & completed',
      _TrialStageTab.all => 'All trial requests',
    };

    return RefreshIndicator(
      onRefresh: _loadInitial,
      color: AppColors.primary,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context)),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sectionTitle,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  _buildSearchBar(),
                ],
              ),
            ),
          ),
          if (_loading && _trials.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading trial requests…'),
            )
          else if (_error != null && _trials.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(message: _error!, onRetry: _loadInitial),
            )
          else if (visibleItems.isEmpty)
            SliverToBoxAdapter(
              child: _buildEmptyState(context, filtering: filtering),
            )
          else
            SliverList.builder(
              itemCount: visibleItems.length,
              itemBuilder: (context, index) {
                final trial = visibleItems[index];
                return _TrialEntryCard(
                  trial: trial,
                  busy: _busy,
                  onTap: () => _showTrialDetail(trial),
                  onAccept: () => _confirmAndRunStatus(trial, 'accept'),
                  onReject: () => _confirmAndRunStatus(trial, 'reject'),
                  onComplete: () => _confirmAndRunStatus(trial, 'complete'),
                  onAssignTrainer: () => _showAssignTrainerSheet(trial),
                  onConvert: () => _showConvertSheet(trial),
                  onViewMember: trial['member_id'] != null
                      ? () => _openLinkedMember(trial)
                      : null,
                );
              },
            ),
          if (_hasMore && _error == null)
            SliverToBoxAdapter(
              child: Center(
                child: GradientButton(
                  label: 'Load more requests',
                  icon: Icons.expand_more_rounded,
                  variant: GradientButtonVariant.secondary,
                  loading: _loadingMore,
                  onPressed: () => _loadTrials(reset: false),
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }
}

class _TrialStatusPill extends StatelessWidget {
  const _TrialStatusPill({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final (color, icon, label) = switch (normalized) {
      'accepted' => (
        AppColors.info,
        Icons.event_available_rounded,
        'Accepted',
      ),
      'completed' => (
        AppColors.success,
        Icons.flag_circle_rounded,
        'Completed',
      ),
      'converted' => (
        AppColors.success,
        Icons.verified_user_rounded,
        'Converted',
      ),
      'rejected' => (
        AppColors.error,
        Icons.cancel_outlined,
        'Declined',
      ),
      _ => (AppColors.warning, Icons.hourglass_top_rounded, 'Pending'),
    };
    return StatusBadge(label: label, color: color, icon: icon);
  }
}

class _TrialEntryCard extends StatelessWidget {
  const _TrialEntryCard({
    required this.trial,
    required this.busy,
    required this.onTap,
    required this.onAccept,
    required this.onReject,
    required this.onComplete,
    required this.onAssignTrainer,
    required this.onConvert,
    this.onViewMember,
  });

  final Map<String, dynamic> trial;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onComplete;
  final VoidCallback onAssignTrainer;
  final VoidCallback onConvert;
  final VoidCallback? onViewMember;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final branch = _trialMap(trial['branch']);
    final trainer = _trialMap(trial['assigned_trainer']);
    final member = _trialMap(trial['member']);
    final status = (trial['status']?.toString() ?? 'pending').toLowerCase();

    final canReject = status == 'pending' || status == 'accepted';
    final canComplete = status == 'accepted';
    final canAssignTrainer = status != 'converted' && status != 'rejected';
    final canConvert = trial.containsKey('can_convert')
        ? trial['can_convert'] == true
        : status == 'accepted' || status == 'completed';
    final conversionBlockReason = _trialText(trial['conversion_block_reason']);

    final contactParts = [
      if (_trialText(trial['phone']) != null) _trialText(trial['phone'])!,
      if (_trialText(trial['email']) != null) _trialText(trial['email'])!,
    ];

    final dateText = _formatTrialDate(trial['preferred_date']);
    final timeText = _trialText(trial['preferred_time']);
    final preferredSlot = timeText != null ? '$dateText · $timeText' : dateText;
    final branchName = _trialText(branch['name']) ?? 'All branches';
    final trainerName = _trialText(trainer['name']);
    final notes = _trialText(trial['notes']);
    final avatarUrl = _trialText(member['photo']);

    final menuButton = PopupMenuButton<_TrialCardAction>(
      tooltip: 'Trial actions',
      enabled: !busy,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      icon: const Icon(
        Icons.more_vert_rounded,
        size: 20,
        color: AppColors.textSecondary,
      ),
      onSelected: (action) {
        switch (action) {
          case _TrialCardAction.details:
            onTap();
          case _TrialCardAction.assignTrainer:
            onAssignTrainer();
          case _TrialCardAction.complete:
            onComplete();
          case _TrialCardAction.convert:
            onConvert();
          case _TrialCardAction.reject:
            onReject();
          case _TrialCardAction.viewMember:
            onViewMember?.call();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: _TrialCardAction.details,
          child: Row(
            children: [
              Icon(Icons.visibility_outlined, size: 18),
              SizedBox(width: 10),
              Text('View details'),
            ],
          ),
        ),
        if (canAssignTrainer)
          const PopupMenuItem(
            value: _TrialCardAction.assignTrainer,
            child: Row(
              children: [
                Icon(Icons.fitness_center_rounded, size: 18),
                SizedBox(width: 10),
                Text('Assign trainer'),
              ],
            ),
          ),
        if (canComplete)
          const PopupMenuItem(
            value: _TrialCardAction.complete,
            child: Row(
              children: [
                Icon(Icons.flag_circle_outlined, size: 18),
                SizedBox(width: 10),
                Text('Mark completed'),
              ],
            ),
          ),
        if (canConvert)
          const PopupMenuItem(
            value: _TrialCardAction.convert,
            child: Row(
              children: [
                Icon(Icons.person_add_alt_1_rounded, size: 18),
                SizedBox(width: 10),
                Text('Convert to member'),
              ],
            ),
          ),
        if (onViewMember != null)
          const PopupMenuItem(
            value: _TrialCardAction.viewMember,
            child: Row(
              children: [
                Icon(Icons.person_outline_rounded, size: 18),
                SizedBox(width: 10),
                Text('View member'),
              ],
            ),
          ),
        if (canReject)
          const PopupMenuItem(
            value: _TrialCardAction.reject,
            child: Row(
              children: [
                Icon(Icons.cancel_outlined, size: 18, color: AppColors.error),
                SizedBox(width: 10),
                Text('Decline', style: TextStyle(color: AppColors.error)),
              ],
            ),
          ),
      ],
    );

    Widget? cardActions;
    if (status == 'pending') {
      cardActions = Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            onPressed: busy ? null : onReject,
            icon: const Icon(Icons.close_rounded, size: 17),
            label: const Text('Decline'),
          ),
          const SizedBox(width: 6),
          TextButton.icon(
            onPressed: busy ? null : onAccept,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 17),
            label: const Text('Accept'),
          ),
        ],
      );
    } else if (status == 'accepted') {
      cardActions = Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        runSpacing: 4,
        children: [
          TextButton.icon(
            onPressed: busy ? null : onComplete,
            icon: const Icon(Icons.flag_circle_outlined, size: 17),
            label: const Text('Complete'),
          ),
          if (canConvert)
            TextButton.icon(
              onPressed: busy ? null : onConvert,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
              label: const Text('Convert'),
            ),
        ],
      );
    } else if (status == 'completed' && canConvert) {
      cardActions = Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: busy ? null : onConvert,
          icon: const Icon(Icons.person_add_alt_1_rounded, size: 17),
          label: const Text('Convert to member'),
        ),
      );
    } else if (status == 'converted' && onViewMember != null) {
      cardActions = Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: busy ? null : onViewMember,
          icon: const Icon(Icons.person_outline_rounded, size: 17),
          label: const Text('View member'),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: _trialText(trial['name']) ?? 'Trial request',
        subtitle: contactParts.isEmpty ? null : contactParts.join(' · '),
        icon: Icons.person_outline_rounded,
        leading: avatarUrl == null
            ? null
            : ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.network(
                  avatarUrl,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const AttendanceEntryIcon(
                    icon: Icons.person_outline_rounded,
                  ),
                ),
              ),
        badge: _TrialStatusPill(status: status),
        trailing: menuButton,
        onTap: onTap,
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _metricCell(theme, 'Preferred slot', preferredSlot),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _metricCell(theme, 'Branch', branchName),
                ],
              ),
            ),
            const Divider(height: 16, color: AppColors.stroke),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
                  onTap: canAssignTrainer && !busy ? onAssignTrainer : null,
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: trainerName != null
                          ? AppColors.primary.withValues(alpha: 0.08)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: trainerName != null
                            ? AppColors.primary.withValues(alpha: 0.18)
                            : AppColors.stroke,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.fitness_center_rounded,
                          size: 13,
                          color: trainerName != null
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          trainerName ?? 'Unassigned trainer',
                          style: theme.labelSmall?.copyWith(
                            color: trainerName != null
                                ? AppColors.primary
                                : AppColors.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (trial['member_id'] != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Linked member',
                      style: theme.labelSmall?.copyWith(
                        color: AppColors.success,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            if (notes != null) ...[
              const SizedBox(height: 8),
              Text(
                notes,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.bodySmall,
              ),
            ],
            if (!canConvert && conversionBlockReason != null) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      conversionBlockReason,
                      style: theme.bodySmall,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
        actions: cardActions,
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

class _TrialDetailSheet extends StatefulWidget {
  const _TrialDetailSheet({
    required this.trial,
    required this.repository,
    required this.onAccept,
    required this.onReject,
    required this.onComplete,
    required this.onAssignTrainer,
    required this.onConvert,
    required this.onViewMember,
  });

  final Map<String, dynamic> trial;
  final AdminRepository repository;
  final Future<void> Function(Map<String, dynamic>) onAccept;
  final Future<void> Function(Map<String, dynamic>) onReject;
  final Future<void> Function(Map<String, dynamic>) onComplete;
  final Future<void> Function(Map<String, dynamic>) onAssignTrainer;
  final Future<void> Function(Map<String, dynamic>) onConvert;
  final Future<void> Function(Map<String, dynamic>) onViewMember;

  @override
  State<_TrialDetailSheet> createState() => _TrialDetailSheetState();
}

class _TrialDetailSheetState extends State<_TrialDetailSheet> {
  late Map<String, dynamic> _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _detail = widget.trial;
    _load();
  }

  Future<void> _load() async {
    final trialId = _trialInt(widget.trial['id']);
    if (trialId == null) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fetched = await widget.repository.fetchGymTrialRequestDetail(trialId);
      if (!mounted) return;
      setState(() {
        if (fetched.isNotEmpty) _detail = fetched;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(error);
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final branch = _trialMap(_detail['branch']);
    final trainer = _trialMap(_detail['assigned_trainer']);
    final member = _trialMap(_detail['member']);
    final status = (_detail['status']?.toString() ?? 'pending').toLowerCase();
    final canAssignTrainer = status != 'converted' && status != 'rejected';
    final canConvert = _detail.containsKey('can_convert')
        ? _detail['can_convert'] == true
        : status == 'accepted' || status == 'completed';
    final conversionBlockReason = _trialText(_detail['conversion_block_reason']);

    return AttendanceSheetFrame(
      title: 'Trial details',
      child: _loading
          ? const LoadingState(label: 'Loading trial details…')
          : _error != null
          ? Padding(
              padding: const EdgeInsets.all(20),
              child: ErrorState(message: _error!, onRetry: _load),
            )
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    children: [
                      Row(
                        children: [
                          AttendanceEntryIcon(
                            icon: Icons.person_outline_rounded,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _trialText(_detail['name']) ?? 'Trial lead',
                                  style: theme.titleLarge,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _trialText(branch['name']) ?? 'Gym-wide',
                                  style: theme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          _TrialStatusPill(status: status),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSoft,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppColors.stroke),
                        ),
                        child: Column(
                          children: [
                            _detailRow(
                              theme,
                              'Phone',
                              _trialText(_detail['phone']) ?? '--',
                            ),
                            const Divider(height: 18, color: AppColors.stroke),
                            _detailRow(
                              theme,
                              'Email',
                              _trialText(_detail['email']) ?? '--',
                            ),
                            const Divider(height: 18, color: AppColors.stroke),
                            _detailRow(
                              theme,
                              'Preferred date',
                              _formatTrialDate(_detail['preferred_date']),
                            ),
                            const Divider(height: 18, color: AppColors.stroke),
                            _detailRow(
                              theme,
                              'Preferred time',
                              _trialText(_detail['preferred_time']) ?? '--',
                            ),
                            const Divider(height: 18, color: AppColors.stroke),
                            _detailRow(
                              theme,
                              'Assigned trainer',
                              _trialText(trainer['name']) ?? 'Unassigned',
                            ),
                            if (_detail['member_id'] != null) ...[
                              const Divider(height: 18, color: AppColors.stroke),
                              _detailRow(
                                theme,
                                'Linked member',
                                _trialText(member['name']) ??
                                    '#${_detail['member_id']}',
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('Desk & follow-up notes', style: theme.titleMedium),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSoft,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.stroke),
                        ),
                        child: Text(
                          _trialText(_detail['notes']) ??
                              'No follow-up notes recorded yet.',
                          style: theme.bodyMedium,
                        ),
                      ),
                      if (!canConvert && conversionBlockReason != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.25),
                            ),
                          ),
                          child: Text(
                            conversionBlockReason,
                            style: theme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                      ],
                      if (canAssignTrainer || _detail['member_id'] != null) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (canAssignTrainer)
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  widget.onAssignTrainer(_detail);
                                },
                                icon: const Icon(
                                  Icons.fitness_center_rounded,
                                  size: 18,
                                ),
                                label: const Text('Assign Trainer'),
                              ),
                            if (_detail['member_id'] != null)
                              OutlinedButton.icon(
                                onPressed: () {
                                  Navigator.pop(context);
                                  widget.onViewMember(_detail);
                                },
                                icon: const Icon(
                                  Icons.person_outline_rounded,
                                  size: 18,
                                ),
                                label: const Text('View Member'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                if (status == 'pending' ||
                    status == 'accepted' ||
                    (status == 'completed' && canConvert)) ...[
                  const Divider(height: 1, color: AppColors.stroke),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: _buildSheetFooter(context, status, canConvert),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildSheetFooter(
    BuildContext context,
    String status,
    bool canConvert,
  ) {
    if (status == 'pending') {
      return Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                foregroundColor: AppColors.error,
              ),
              onPressed: () {
                Navigator.pop(context);
                widget.onReject(_detail);
              },
              icon: const Icon(Icons.close_rounded, size: 18),
              label: const Text('Decline'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: GradientButton(
              label: 'Accept',
              icon: Icons.check_circle_outline_rounded,
              expanded: true,
              onPressed: () {
                Navigator.pop(context);
                widget.onAccept(_detail);
              },
            ),
          ),
        ],
      );
    }
    if (status == 'accepted') {
      return Row(
        children: [
          if (canConvert) ...[
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                onPressed: () {
                  Navigator.pop(context);
                  widget.onComplete(_detail);
                },
                icon: const Icon(Icons.flag_circle_outlined, size: 18),
                label: const Text('Complete'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GradientButton(
                label: 'Convert',
                icon: Icons.person_add_alt_1_rounded,
                expanded: true,
                onPressed: () {
                  Navigator.pop(context);
                  widget.onConvert(_detail);
                },
              ),
            ),
          ] else
            Expanded(
              child: GradientButton(
                label: 'Mark Completed',
                icon: Icons.flag_circle_outlined,
                expanded: true,
                onPressed: () {
                  Navigator.pop(context);
                  widget.onComplete(_detail);
                },
              ),
            ),
        ],
      );
    }
    return GradientButton(
      label: 'Convert to Member',
      icon: Icons.person_add_alt_1_rounded,
      expanded: true,
      onPressed: () {
        Navigator.pop(context);
        widget.onConvert(_detail);
      },
    );
  }

  Widget _detailRow(TextTheme theme, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(label, style: theme.bodySmall),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: theme.titleSmall,
          ),
        ),
      ],
    );
  }
}

class _TrialAssignTrainerSheet extends StatefulWidget {
  const _TrialAssignTrainerSheet({
    required this.trial,
    required this.trainers,
    required this.repository,
  });

  final Map<String, dynamic> trial;
  final List<Map<String, dynamic>> trainers;
  final AdminRepository repository;

  @override
  State<_TrialAssignTrainerSheet> createState() =>
      _TrialAssignTrainerSheetState();
}

class _TrialAssignTrainerSheetState extends State<_TrialAssignTrainerSheet> {
  late int? _selectedTrainerId;
  late final TextEditingController _notesController;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final trainerMap = _trialMap(widget.trial['assigned_trainer']);
    final current =
        _trialInt(trainerMap['id']) ??
        _trialInt(widget.trial['assigned_trainer_id']);
    _selectedTrainerId =
        widget.trainers.any((t) => _trialInt(t['id']) == current)
        ? current
        : null;
    _notesController = TextEditingController(
      text: _trialText(widget.trial['notes']) ?? '',
    );
  }

  @override
  void dispose() {
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final trialId = _trialInt(widget.trial['id']);
    if (trialId == null || _saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.assignGymTrialTrainer(
        trialId,
        assignedTrainerId: _selectedTrainerId,
        notes: _notesController.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final leadName = _trialText(widget.trial['name']) ?? 'Trial lead';
    final validTrainers = widget.trainers
        .where((t) => _trialInt(t['id']) != null)
        .toList();

    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'Assign trainer',
        busy: _saving,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                children: [
                  Text('Trial lead', style: theme.labelLarge),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.stroke),
                    ),
                    child: Row(
                      children: [
                        const AttendanceEntryIcon(
                          icon: Icons.person_outline_rounded,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(leadName, style: theme.titleMedium),
                              if (_trialText(widget.trial['preferred_date']) !=
                                  null)
                                Text(
                                  'Preferred: ${_formatTrialDate(widget.trial['preferred_date'])}',
                                  style: theme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text('Select trainer', style: theme.titleMedium),
                  const SizedBox(height: 8),
                  _trainerOptionCard(
                    theme,
                    trainerId: null,
                    title: 'Unassigned',
                    subtitle: 'Keep trial in unassigned floor queue',
                    icon: Icons.person_off_outlined,
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < validTrainers.length; i++) ...[
                    _trainerOptionCard(
                      theme,
                      trainerId: _trialInt(validTrainers[i]['id']),
                      title:
                          validTrainers[i]['name']?.toString() ?? 'Trainer',
                      subtitle:
                          _trialText(validTrainers[i]['specialty']) ??
                          _trialText(validTrainers[i]['email']) ??
                          'Floor trainer',
                      icon: Icons.fitness_center_rounded,
                    ),
                    if (i < validTrainers.length - 1) const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _notesController,
                    enabled: !_saving,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Assignment notes (optional)',
                      hintText: 'Add goals, schedule preferences, or remarks',
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: GradientButton(
                label: _saving ? 'Saving…' : 'Save Assignment',
                icon: Icons.check_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trainerOptionCard(
    TextTheme theme, {
    required int? trainerId,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final selected = _selectedTrainerId == trainerId;
    return InkWell(
      onTap: _saving
          ? null
          : () => setState(() => _selectedTrainerId = trainerId),
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.07)
              : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.stroke,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.primary.withValues(alpha: 0.14)
                    : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: selected
                      ? AppColors.primary.withValues(alpha: 0.24)
                      : AppColors.stroke,
                ),
              ),
              child: Icon(
                icon,
                size: 19,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(subtitle, style: theme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 20,
              color: selected ? AppColors.primary : AppColors.strokeStrong,
            ),
          ],
        ),
      ),
    );
  }
}

class _TrialConvertSheet extends StatefulWidget {
  const _TrialConvertSheet({
    required this.trial,
    required this.branches,
    required this.trainers,
    required this.repository,
  });

  final Map<String, dynamic> trial;
  final List<Map<String, dynamic>> branches;
  final List<Map<String, dynamic>> trainers;
  final AdminRepository repository;

  @override
  State<_TrialConvertSheet> createState() => _TrialConvertSheetState();
}

class _TrialConvertSheetState extends State<_TrialConvertSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _lookupController;
  late final TextEditingController _notesController;

  String _accountMode = 'new';
  Map<String, dynamic>? _linkedExistingUser;
  List<Map<String, dynamic>> _lookupMatches = const [];
  int? _selectedBranchId;
  int? _selectedTrainerId;

  bool _lookupBusy = false;
  bool _saving = false;
  String? _lookupError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final branch = _trialMap(widget.trial['branch']);
    final trainer = _trialMap(widget.trial['assigned_trainer']);

    _nameController = TextEditingController(
      text: widget.trial['name']?.toString() ?? '',
    );
    _emailController = TextEditingController(
      text: widget.trial['email']?.toString() ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.trial['phone']?.toString() ?? '',
    );
    _lookupController = TextEditingController(
      text: widget.trial['email']?.toString() ?? '',
    );
    _notesController = TextEditingController(
      text: widget.trial['notes']?.toString() ?? '',
    );

    final candidateBranch =
        _trialInt(widget.trial['branch_id']) ?? _trialInt(branch['id']);
    _selectedBranchId =
        widget.branches.any((b) => _trialInt(b['id']) == candidateBranch)
        ? candidateBranch
        : _trialInt(widget.branches.firstOrNull?['id']);

    final candidateTrainer =
        _trialInt(widget.trial['assigned_trainer_id']) ??
        _trialInt(trainer['id']);
    _selectedTrainerId =
        widget.trainers.any((t) => _trialInt(t['id']) == candidateTrainer)
        ? candidateTrainer
        : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _lookupController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _lookupUsers() async {
    final query = _lookupController.text.trim();
    if (query.length < 2) {
      setState(
        () => _lookupError = 'Enter at least 2 characters to search accounts.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _lookupBusy = true;
      _lookupError = null;
    });
    try {
      final matches = await widget.repository.searchEligibleUsers(
        targetType: 'member',
        query: query,
      );
      if (!mounted) return;
      setState(() {
        _lookupMatches = matches;
        if (matches.isEmpty) {
          _lookupError = 'No matching account found for "$query".';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _lookupError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _lookupBusy = false);
    }
  }

  Future<void> _submit() async {
    final trialId = _trialInt(widget.trial['id']);
    if (trialId == null || _saving) return;
    if (_accountMode == 'existing' && _linkedExistingUser == null) {
      setState(
        () => _submitError =
            'Select an existing Gym Atlas user or switch back to New member.',
      );
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _submitError = null;
    });
    try {
      final response = await widget.repository.convertGymTrialRequest(trialId, {
        if (_accountMode == 'existing' && _linkedExistingUser?['id'] != null)
          'existing_user_id': _trialInt(_linkedExistingUser!['id']),
        'name': _nameController.text.trim(),
        'email': _emailController.text.trim(),
        'phone': _phoneController.text.trim(),
        'branch_id': _selectedBranchId,
        'assigned_trainer_user_id': _selectedTrainerId,
        'notes': _notesController.text.trim(),
      });
      if (!mounted) return;
      final member = _trialMap(response['member']);
      Navigator.pop(
        context,
        _trialText(member['name']) ?? _nameController.text.trim(),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _submitError = userFacingError(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'Convert to member',
        busy: _saving,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  children: [
                    AtlasPillTabBar(
                      surface: AppColors.surfaceSoft,
                      borderColor: AppColors.stroke,
                      expand: true,
                      children: [
                        AtlasPillTab(
                          label: 'New member',
                          icon: Icons.person_add_alt_1_rounded,
                          active: _accountMode == 'new',
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          compact: true,
                          onTap: _saving
                              ? () {}
                              : () => setState(() {
                                  _accountMode = 'new';
                                  _linkedExistingUser = null;
                                  _submitError = null;
                                }),
                        ),
                        AtlasPillTab(
                          label: 'Existing user',
                          icon: Icons.person_search_rounded,
                          active: _accountMode == 'existing',
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          compact: true,
                          onTap: _saving
                              ? () {}
                              : () => setState(() {
                                  _accountMode = 'existing';
                                  _submitError = null;
                                }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_accountMode == 'existing') ...[
                      if (_linkedExistingUser != null)
                        Material(
                          color: AppColors.primary.withValues(alpha: 0.06),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: AppColors.primary.withValues(alpha: 0.30),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: AttendanceMemberTile(
                            member: _linkedExistingUser!,
                            selected: true,
                            trailing: TextButton(
                              onPressed: _saving
                                  ? null
                                  : () => setState(
                                      () => _linkedExistingUser = null,
                                    ),
                              child: const Text('Change'),
                            ),
                          ),
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _lookupController,
                                enabled: !_saving && !_lookupBusy,
                                textInputAction: TextInputAction.search,
                                onSubmitted: (_) => _lookupUsers(),
                                decoration: const InputDecoration(
                                  labelText: 'Find Gym Atlas account',
                                  hintText: 'Name, email, or phone',
                                  prefixIcon: Icon(Icons.search_rounded),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            AdminHeaderActionButton(
                              icon: _lookupBusy
                                  ? Icons.hourglass_top_rounded
                                  : Icons.arrow_forward_rounded,
                              tooltip: 'Search accounts',
                              onTap: _lookupBusy ? () {} : _lookupUsers,
                            ),
                          ],
                        ),
                        if (_lookupError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _lookupError!,
                            style: theme.bodySmall?.copyWith(
                              color: AppColors.error,
                            ),
                          ),
                        ],
                        if (_lookupMatches.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Material(
                            color: AppColors.surfaceSoft,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                              side: const BorderSide(color: AppColors.stroke),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (
                                  var i = 0;
                                  i < _lookupMatches.length;
                                  i++
                                ) ...[
                                  AttendanceMemberTile(
                                    member: _lookupMatches[i],
                                    onTap: () => setState(() {
                                      final picked = _lookupMatches[i];
                                      _linkedExistingUser = picked;
                                      _lookupMatches = const [];
                                      if (_nameController.text.trim().isEmpty &&
                                          picked['name'] != null) {
                                        _nameController.text =
                                            picked['name'].toString();
                                      }
                                      if (_emailController.text
                                              .trim()
                                              .isEmpty &&
                                          picked['email'] != null) {
                                        _emailController.text =
                                            picked['email'].toString();
                                      }
                                      if (_phoneController.text
                                              .trim()
                                              .isEmpty &&
                                          picked['phone'] != null) {
                                        _phoneController.text =
                                            picked['phone'].toString();
                                      }
                                    }),
                                  ),
                                  if (i < _lookupMatches.length - 1)
                                    const Divider(
                                      height: 1,
                                      color: AppColors.stroke,
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                      const SizedBox(height: 16),
                      const Divider(height: 1, color: AppColors.stroke),
                      const SizedBox(height: 16),
                    ],
                    Text('Member details', style: theme.titleMedium),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nameController,
                      enabled: !_saving,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Full name',
                        prefixIcon: Icon(Icons.person_outline_rounded),
                      ),
                      validator: (v) => (v ?? '').trim().isEmpty
                          ? 'Member name is required'
                          : null,
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _emailController,
                      enabled: !_saving,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email address',
                        prefixIcon: Icon(Icons.alternate_email_rounded),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _phoneController,
                      enabled: !_saving,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone',
                        prefixIcon: Icon(Icons.phone_outlined),
                      ),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                      initialValue: _selectedBranchId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Branch',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      items: widget.branches
                          .where((b) => _trialInt(b['id']) != null)
                          .map(
                            (b) => DropdownMenuItem<int?>(
                              value: _trialInt(b['id']),
                              child: Text(b['name']?.toString() ?? 'Branch'),
                            ),
                          )
                          .toList(),
                      onChanged: _saving
                          ? null
                          : (value) =>
                              setState(() => _selectedBranchId = value),
                    ),
                    const SizedBox(height: 14),
                    DropdownButtonFormField<int?>(
                      initialValue: _selectedTrainerId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Assigned trainer',
                        prefixIcon: Icon(Icons.fitness_center_rounded),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('No trainer'),
                        ),
                        ...widget.trainers
                            .where((t) => _trialInt(t['id']) != null)
                            .map(
                              (t) => DropdownMenuItem<int?>(
                                value: _trialInt(t['id']),
                                child: Text(t['name']?.toString() ?? 'Trainer'),
                              ),
                            ),
                      ],
                      onChanged: _saving
                          ? null
                          : (value) =>
                              setState(() => _selectedTrainerId = value),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _notesController,
                      enabled: !_saving,
                      minLines: 2,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Onboarding notes (optional)',
                      ),
                    ),
                    if (_submitError != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _submitError!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: GradientButton(
                label: _saving ? 'Converting…' : 'Convert to Member',
                icon: Icons.person_add_alt_1_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving ? null : _submit,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
