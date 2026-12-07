import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:gym_flutter_core/metric_trend_chart.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

class GymReportsWorkspace extends StatefulWidget {
  const GymReportsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<GymReportsWorkspace> createState() => _GymReportsWorkspaceState();
}

class _GymReportsWorkspaceState extends State<GymReportsWorkspace> {
  static const Map<String, String> _defaultReportOptions = <String, String>{
    'overview': 'Overview',
    'revenue': 'Revenue',
    'dues': 'Dues',
    'memberships': 'Memberships',
    'attendance': 'Attendance',
    'trainers': 'Trainers',
    'custom-fees': 'Custom Fees',
    'leads': 'Leads',
    'inactive-members': 'Inactive',
    'branch-comparison': 'Branches',
  };

  static const Map<String, String> _defaultStatusOptions = <String, String>{
    'active': 'Active',
    'expired': 'Expired',
    'expiring-soon': 'Expiring Soon',
    'partial': 'Partial',
    'overdue': 'Overdue',
    'pending': 'Pending',
    'completed': 'Completed',
    'converted': 'Converted',
  };

  final TextEditingController _startDateController = TextEditingController();
  final TextEditingController _endDateController = TextEditingController();
  final TextEditingController _rowSearchController = TextEditingController();

  String _reportKey = 'overview';
  String? _datePreset;
  bool _loading = true;
  bool _exporting = false;
  bool? _preferTableOverride;
  String? _error;

  Map<String, dynamic> _report = const {};
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _trainers = const [];
  List<Map<String, dynamic>> _plans = const [];
  Map<String, String> _statuses = _defaultStatusOptions;

  int? _branchId;
  int? _trainerId;
  int? _planId;
  String? _status;

  int get _activeFilterCount =>
      (_startDateController.text.trim().isNotEmpty ? 1 : 0) +
      (_endDateController.text.trim().isNotEmpty ? 1 : 0) +
      (_branchId != null ? 1 : 0) +
      (_trainerId != null ? 1 : 0) +
      (_planId != null ? 1 : 0) +
      (_status != null && _status!.isNotEmpty ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _loadOptions();
    _loadReport();
  }

  @override
  void dispose() {
    _startDateController.dispose();
    _endDateController.dispose();
    _rowSearchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _normalizeTrainers(Iterable<dynamic> rawItems) {
    final normalized = <Map<String, dynamic>>[];
    final seenIds = <int>{};
    for (final entry in rawItems) {
      final map = _rMap(entry);
      final user = _rMap(map['user']);
      final id =
          _rInt(map['user_id']) ?? _rInt(user['id']) ?? _rInt(map['id']);
      if (id == null || !seenIds.add(id)) continue;
      final name =
          _rText(user['name']) ?? _rText(map['name']) ?? 'Trainer';
      normalized.add({'id': id, 'name': name});
    }
    return normalized;
  }

  Future<void> _loadOptions() async {
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        widget.repository.fetchCollection('/gym/trainers', perPage: 100),
        widget.repository.fetchCollection('/gym/membership-plans', perPage: 100),
      ]);
      if (!mounted) return;
      setState(() {
        if (_branches.isEmpty) _branches = results[0].items;
        if (_trainers.isEmpty) {
          _trainers = _normalizeTrainers(results[1].items);
        }
        if (_plans.isEmpty) _plans = results[2].items;
      });
    } catch (_) {
      // Filter options also populate from report['filter_options'].
    }
  }

  Future<void> _loadReport() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await widget.repository.fetchGymReport(
        _reportKey,
        queryParameters: {
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
          if (_trainerId != null) 'trainer_id': _trainerId,
          if (_planId != null) 'plan_id': _planId,
          if (_status != null && _status!.isNotEmpty) 'status': _status,
        },
      );
      if (!mounted) return;

      final filters = _rMap(report['filters']);
      final filterOptions = _rMap(report['filter_options']);
      if (_startDateController.text.trim().isEmpty &&
          _rText(filters['start_date']) != null) {
        _startDateController.text = filters['start_date'].toString();
      }
      if (_endDateController.text.trim().isEmpty &&
          _rText(filters['end_date']) != null) {
        _endDateController.text = filters['end_date'].toString();
      }

      setState(() {
        _report = report;
        final optBranches =
            (filterOptions['branches'] as List<dynamic>? ?? const [])
                .map(_rMap)
                .toList();
        if (optBranches.isNotEmpty) _branches = optBranches;
        final optTrainers = _normalizeTrainers(
          filterOptions['trainers'] as List<dynamic>? ?? const [],
        );
        if (optTrainers.isNotEmpty) _trainers = optTrainers;
        final optPlans =
            (filterOptions['plans'] as List<dynamic>? ?? const [])
                .map(_rMap)
                .toList();
        if (optPlans.isNotEmpty) _plans = optPlans;

        final optStatuses = _rMap(filterOptions['statuses']);
        if (optStatuses.isNotEmpty) {
          _statuses = optStatuses.map((k, v) => MapEntry(k, v.toString()));
        }

        if (_branchId != null &&
            !_branches.any((b) => _rInt(b['id']) == _branchId)) {
          _branchId = null;
        }
        if (_trainerId != null &&
            !_trainers.any((t) => _rInt(t['id']) == _trainerId)) {
          _trainerId = null;
        }
        if (_planId != null && !_plans.any((p) => _rInt(p['id']) == _planId)) {
          _planId = null;
        }
        if (_status != null && !_statuses.containsKey(_status)) {
          _status = null;
        }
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

  Future<void> _exportReport() async {
    setState(() => _exporting = true);
    try {
      final bytes = await widget.repository.exportGymReport(
        _reportKey,
        filters: {
          if (_startDateController.text.trim().isNotEmpty)
            'start_date': _startDateController.text.trim(),
          if (_endDateController.text.trim().isNotEmpty)
            'end_date': _endDateController.text.trim(),
          'branch_id': _branchId,
          if (_trainerId != null) 'trainer_id': _trainerId,
          if (_planId != null) 'plan_id': _planId,
          if (_status != null && _status!.isNotEmpty) 'status': _status,
        },
      );
      if (!mounted) return;
      final stamp = DateFormat('yyyyMMdd-HHmm').format(indiaNow());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-$_reportKey-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
      }
    }
  }

  void _applyDatePreset(String key) {
    final today = indiaNow();
    final end = DateTime(today.year, today.month, today.day);
    final DateTime start = switch (key) {
      '7d' => end.subtract(const Duration(days: 6)),
      '30d' => end.subtract(const Duration(days: 29)),
      'month' => DateTime(end.year, end.month, 1),
      '90d' => end.subtract(const Duration(days: 89)),
      _ => end.subtract(const Duration(days: 29)),
    };
    setState(() {
      _datePreset = key;
      _startDateController.text = DateFormat('yyyy-MM-dd').format(start);
      _endDateController.text = DateFormat('yyyy-MM-dd').format(end);
    });
    _loadReport();
  }

  Future<void> _openFilterSheet() async {
    final startCtrl = TextEditingController(text: _startDateController.text);
    final endCtrl = TextEditingController(text: _endDateController.text);
    var branchDraft = _branchId;
    var trainerDraft = _trainerId;
    var planDraft = _planId;
    var statusDraft = _status;
    String? validationError;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [startCtrl, endCtrl],
        child: StatefulBuilder(
          builder: (context, updateSheet) {
            final safeBranch =
                branchDraft != null &&
                    _branches.any((b) => _rInt(b['id']) == branchDraft)
                ? branchDraft
                : null;
            final safeTrainer =
                trainerDraft != null &&
                    _trainers.any((t) => _rInt(t['id']) == trainerDraft)
                ? trainerDraft
                : null;
            final safePlan =
                planDraft != null &&
                    _plans.any((p) => _rInt(p['id']) == planDraft)
                ? planDraft
                : null;
            final safeStatus =
                statusDraft != null && _statuses.containsKey(statusDraft)
                ? statusDraft
                : null;

            Future<void> pickDate(TextEditingController target) async {
              final now = indiaNow();
              final initial =
                  tryParseIndiaDate(target.text.trim()) ??
                  DateTime(now.year, now.month, now.day);
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(now.year - 5),
                lastDate: DateTime(now.year + 2),
              );
              if (picked != null) {
                updateSheet(() {
                  validationError = null;
                  target.text = DateFormat('yyyy-MM-dd').format(picked);
                });
              }
            }

            return MemberTaskSheet(
              title: 'Filter report',
              sections: [
                MemberSheetPanel(
                  title: 'Date range',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextFormField(
                        controller: startCtrl,
                        readOnly: true,
                        onTap: () => pickDate(startCtrl),
                        decoration: InputDecoration(
                          labelText: 'Start date',
                          prefixIcon: const Icon(
                            Icons.calendar_today_outlined,
                            size: 18,
                          ),
                          suffixIcon: startCtrl.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear start date',
                                  onPressed: () => updateSheet(() {
                                    validationError = null;
                                    startCtrl.clear();
                                  }),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                ),
                        ),
                      ),
                      TextFormField(
                        controller: endCtrl,
                        readOnly: true,
                        onTap: () => pickDate(endCtrl),
                        decoration: InputDecoration(
                          labelText: 'End date',
                          prefixIcon: const Icon(
                            Icons.event_available_outlined,
                            size: 18,
                          ),
                          suffixIcon: endCtrl.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear end date',
                                  onPressed: () => updateSheet(() {
                                    validationError = null;
                                    endCtrl.clear();
                                  }),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Dimensions',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      DropdownButtonFormField<int?>(
                        initialValue: safeBranch,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Branch',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All branches'),
                          ),
                          for (final branch in _branches)
                            if (_rInt(branch['id']) case final id?)
                              DropdownMenuItem<int?>(
                                value: id,
                                child: Text(
                                  _rText(branch['name']) ?? 'Branch',
                                ),
                              ),
                        ],
                        onChanged: (value) =>
                            updateSheet(() => branchDraft = value),
                      ),
                      DropdownButtonFormField<int?>(
                        initialValue: safeTrainer,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Trainer',
                          prefixIcon: Icon(Icons.fitness_center_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All trainers'),
                          ),
                          for (final trainer in _trainers)
                            if (_rInt(trainer['id']) case final id?)
                              DropdownMenuItem<int?>(
                                value: id,
                                child: Text(
                                  _rText(trainer['name']) ?? 'Trainer',
                                ),
                              ),
                        ],
                        onChanged: (value) =>
                            updateSheet(() => trainerDraft = value),
                      ),
                      DropdownButtonFormField<int?>(
                        initialValue: safePlan,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Membership plan',
                          prefixIcon: Icon(Icons.workspace_premium_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All plans'),
                          ),
                          for (final plan in _plans)
                            if (_rInt(plan['id']) case final id?)
                              DropdownMenuItem<int?>(
                                value: id,
                                child: Text(_rText(plan['name']) ?? 'Plan'),
                              ),
                        ],
                        onChanged: (value) =>
                            updateSheet(() => planDraft = value),
                      ),
                      DropdownButtonFormField<String?>(
                        initialValue: safeStatus,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Status',
                          prefixIcon: Icon(Icons.flag_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('All statuses'),
                          ),
                          for (final entry in _statuses.entries)
                            DropdownMenuItem<String?>(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (value) =>
                            updateSheet(() => statusDraft = value),
                      ),
                    ],
                  ),
                ),
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (validationError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        validationError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 46),
                          ),
                          onPressed: () => Navigator.pop(sheetContext, false),
                          child: const Text('Clear filters'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: GradientButton(
                          label: 'Apply filters',
                          icon: Icons.check_rounded,
                          expanded: true,
                          onPressed: () {
                            final start = tryParseIndiaDate(
                              startCtrl.text.trim(),
                            );
                            final end = tryParseIndiaDate(endCtrl.text.trim());
                            if (start != null && end != null && start.isAfter(end)) {
                              updateSheet(
                                () => validationError =
                                    'Start date cannot be after end date.',
                              );
                              return;
                            }
                            Navigator.pop(sheetContext, true);
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );

    if (!mounted || applied == null) return;
    if (applied) {
      setState(() {
        _startDateController.text = startCtrl.text.trim();
        _endDateController.text = endCtrl.text.trim();
        _datePreset = null;
        _branchId = branchDraft;
        _trainerId = trainerDraft;
        _planId = planDraft;
        _status = statusDraft;
      });
    } else {
      setState(() {
        _startDateController.clear();
        _endDateController.clear();
        _datePreset = null;
        _branchId = null;
        _trainerId = null;
        _planId = null;
        _status = null;
      });
    }
    await _loadReport();
  }

  List<MetricChartPoint> _parseChartPoints(Object? rawSeries) {
    final entries = (rawSeries as List<dynamic>? ?? const []).whereType<Map>();
    return entries.map((entry) {
      final rawDate = entry['date']?.toString() ?? '';
      final parsedDate = tryParseIndiaDate(rawDate);
      final label = _rText(entry['label']) ??
          (parsedDate != null
              ? DateFormat('dd MMM').format(parsedDate)
              : rawDate);
      final value =
          (entry['value'] as num?)?.toDouble() ??
          double.tryParse('${entry['value']}') ??
          0.0;
      return MetricChartPoint(
        label: label,
        value: value,
        timestamp: parsedDate,
      );
    }).toList();
  }

  String? _filterBranchName() => _branchId == null
      ? null
      : _rText(_branches.where((b) => _rInt(b['id']) == _branchId).firstOrNull?['name']);

  String? _filterTrainerName() => _trainerId == null
      ? null
      : _rText(_trainers.where((t) => _rInt(t['id']) == _trainerId).firstOrNull?['name']);

  String? _filterPlanName() => _planId == null
      ? null
      : _rText(_plans.where((p) => _rInt(p['id']) == _planId).firstOrNull?['name']);

  Future<void> _openRowDetailSheet(
    List<String> columns,
    List<String> row,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => MemberTaskSheet(
        title: 'Row details',
        sections: [
          MemberSheetPanel(
            title: row.isNotEmpty ? row[0] : 'Summary',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (var i = 0; i < row.length; i++) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.stroke),
                  _ReportDetailRow(
                    label: i < columns.length ? columns[i] : 'Field ${i + 1}',
                    value: row[i],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final serverOptions = _rMap(_report['report_options']).map(
      (key, value) => MapEntry(key, value.toString()),
    );
    final reportOptions = <String, String>{
      ..._defaultReportOptions,
      ...serverOptions,
    };
    final summaryCards = (_report['summary_cards'] as List<dynamic>? ?? const [])
        .map(_rMap)
        .toList();
    final chartCards = (_report['chart_cards'] as List<dynamic>? ?? const [])
        .map(_rMap)
        .toList();
    final reportCharts = _rMap(_report['charts']);
    final singleSeriesPoints = _parseChartPoints(_report['chart_series']);
    final overviewRevenuePoints = _parseChartPoints(reportCharts['revenue']);
    final overviewAttendancePoints = _parseChartPoints(
      reportCharts['attendance'],
    );

    final overviewSeries = <_ReportSeriesConfig>[
      if (singleSeriesPoints.isEmpty && overviewAttendancePoints.isNotEmpty)
        () {
          final totalVisits = overviewAttendancePoints.fold<int>(
            0,
            (sum, p) => sum + p.value.round(),
          );
          return _ReportSeriesConfig(
            id: 'attendance',
            tabLabel: 'Attendance',
            tabIcon: Icons.how_to_reg_rounded,
            chartTitle: 'Attendance Trend',
            chartSubtitle: 'Member check-ins across selected period',
            summaryBadgeLabel:
                '$totalVisits check-in${totalVisits == 1 ? '' : 's'}',
            summaryBadgeColor: AppColors.primary,
            accentColor: AppColors.primaryBright,
            points: overviewAttendancePoints,
            unit: ' check-ins',
            emptyMessage: 'No check-ins recorded in the selected period.',
          );
        }(),
      if (singleSeriesPoints.isEmpty && overviewRevenuePoints.isNotEmpty)
        () {
          final totalRevenue = overviewRevenuePoints.fold<double>(
            0,
            (sum, p) => sum + p.value,
          );
          return _ReportSeriesConfig(
            id: 'revenue',
            tabLabel: 'Collections',
            tabIcon: Icons.payments_rounded,
            chartTitle: 'Revenue Trend',
            chartSubtitle: 'Recorded collections across selected period',
            summaryBadgeLabel: '${_formatRupees(totalRevenue)} collected',
            summaryBadgeColor: AppColors.accentPurple,
            accentColor: AppColors.accentPurple,
            points: overviewRevenuePoints,
            unitPrefix: '₹',
            emptyMessage: 'No collections recorded in the selected period.',
          );
        }(),
    ];

    final rows = (_report['rows'] as List<dynamic>? ?? const [])
        .map((e) => (e as List<dynamic>).map((c) => c.toString()).toList())
        .toList();
    final columns = (_report['columns'] as List<dynamic>? ?? const [])
        .map((e) => e.toString())
        .toList();
    final rowSearch = _rowSearchController.text.trim().toLowerCase();
    final filteredRows = rowSearch.isEmpty
        ? rows
        : rows
              .where(
                (row) => row.any(
                  (cell) => cell.toLowerCase().contains(rowSearch),
                ),
              )
              .toList();
    final emptyState = _rMap(_report['empty_state']);

    final dateRangeText =
        (_startDateController.text.trim().isNotEmpty ||
            _endDateController.text.trim().isNotEmpty)
        ? '${_startDateController.text.trim().isEmpty ? 'Start' : _startDateController.text.trim()} → ${_endDateController.text.trim().isEmpty ? 'Today' : _endDateController.text.trim()}'
        : 'Current period';

    final screenWidth = MediaQuery.sizeOf(context).width;
    final showTable = _preferTableOverride ?? screenWidth >= 560;
    final theme = Theme.of(context).textTheme;

    final primaryKpis = summaryCards.take(3).toList();
    final extraKpis = summaryCards.skip(3).toList();
    final activeDimensionChips = <({String label, VoidCallback onClear})>[
      if (_filterBranchName() case final name?)
        (
          label: 'Branch: $name',
          onClear: () {
            setState(() => _branchId = null);
            _loadReport();
          },
        ),
      if (_filterTrainerName() case final name?)
        (
          label: 'Trainer: $name',
          onClear: () {
            setState(() => _trainerId = null);
            _loadReport();
          },
        ),
      if (_filterPlanName() case final name?)
        (
          label: 'Plan: $name',
          onClear: () {
            setState(() => _planId = null);
            _loadReport();
          },
        ),
      if (_status != null && _statuses.containsKey(_status))
        (
          label: 'Status: ${_statuses[_status]!}',
          onClear: () {
            setState(() => _status = null);
            _loadReport();
          },
        ),
    ];

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _loadReport,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text('Gym Reports', style: theme.headlineSmall),
                      Text(
                        '$dateRangeText · ${_rText(_report['description']) ?? 'Analytics across collections, dues, and visits.'}',
                        style: theme.bodySmall,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AdminHeaderActionButton(
                  icon: Icons.tune_rounded,
                  tooltip: 'Filter report',
                  count: _activeFilterCount,
                  onTap: _openFilterSheet,
                ),
              ],
            ),
            if (!_loading && _error == null && primaryKpis.isNotEmpty) ...[
              const SizedBox(height: 12),
              TeamRosterSummary(
                valueStyle: theme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                metrics: {
                  for (final card in primaryKpis)
                    (_rText(card['label']) ?? 'Metric'):
                        _rText(card['value']) ?? '--',
                },
              ),
              const Divider(height: 1, color: AppColors.stroke),
            ],
            const SizedBox(height: 12),
            GradientButton(
              label: _exporting ? 'Preparing CSV...' : 'Export CSV report',
              icon: Icons.file_download_outlined,
              loading: _exporting,
              expanded: true,
              onPressed: _loading || _exporting ? null : _exportReport,
            ),
            const SizedBox(height: 12),
            AtlasPillTabBar(
              surface: AppColors.surfaceOverlay,
              borderColor: AppColors.stroke,
              expand: false,
              children: [
                for (final entry in reportOptions.entries)
                  AtlasPillTab(
                    label: entry.value,
                    icon: _reportIcon(entry.key),
                    active: _reportKey == entry.key,
                    activeColor: AppColors.primary,
                    activeBorderColor: AppColors.primaryBright,
                    inactiveColor: AppColors.textSecondary,
                    onTap: () {
                      if (_reportKey == entry.key) return;
                      setState(() {
                        _reportKey = entry.key;
                        _rowSearchController.clear();
                      });
                      _loadReport();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final preset in const [
                    ('7d', '7D'),
                    ('30d', '30D'),
                    ('month', 'This month'),
                    ('90d', '90D'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(preset.$2),
                        selected: _datePreset == preset.$1,
                        onSelected: (_) => _applyDatePreset(preset.$1),
                      ),
                    ),
                ],
              ),
            ),
            if (activeDimensionChips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final chip in activeDimensionChips)
                    InputChip(
                      label: Text(chip.label),
                      onDeleted: chip.onClear,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            if (_loading)
              const LoadingState(label: 'Loading report analytics...')
            else if (_error != null)
              ErrorState(message: _error!, onRetry: _loadReport)
            else ...[
              if (extraKpis.isNotEmpty) ...[
                _buildHighlightGrid(extraKpis, AppColors.primary),
                const SizedBox(height: 16),
              ],
              if (singleSeriesPoints.isNotEmpty) ...[
                MemberSheetPanel(
                  child: MetricTrendChart(
                    embedded: true,
                    title: _rText(_report['chart_title']) ?? 'Daily Trend',
                    subtitle:
                        _rText(_report['report_description']) ??
                        _rText(_report['description']),
                    points: singleSeriesPoints,
                    accentColor: _reportKey == 'revenue'
                        ? AppColors.success
                        : AppColors.primaryBright,
                    unitPrefix: _reportKey == 'revenue' ? '₹' : '',
                    unit: _reportKey == 'revenue'
                        ? ''
                        : (_rText(_report['chart_unit']) != null
                              ? ' ${_rText(_report['chart_unit'])}'
                              : ''),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (overviewSeries.isNotEmpty) ...[
                _ReportTabbedTrendCard(
                  key: const ValueKey('admin-reports-trend-card'),
                  periodLabel: 'Selected period total',
                  series: overviewSeries,
                ),
                const SizedBox(height: 16),
              ],
              if (chartCards.isNotEmpty) ...[
                MemberSheetPanel(
                  title: 'Period Highlights',
                  child: _buildHighlightGrid(
                    chartCards,
                    AppColors.accentPurple,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Breakdown (${filteredRows.length})',
                      style: theme.titleMedium,
                    ),
                  ),
                  if (rows.isNotEmpty)
                    IconButton(
                      tooltip: showTable
                          ? 'Switch to card view'
                          : 'Switch to table view',
                      onPressed: () =>
                          setState(() => _preferTableOverride = !showTable),
                      icon: Icon(
                        showTable
                            ? Icons.view_agenda_outlined
                            : Icons.table_chart_outlined,
                        size: 20,
                      ),
                    ),
                ],
              ),
              if (rows.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _rowSearchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search report rows…',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _rowSearchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear row search',
                            onPressed: () {
                              _rowSearchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (filteredRows.isEmpty)
                EmptyState(
                  title: _rText(emptyState['title']) ?? 'No report data',
                  message: rowSearch.isNotEmpty
                      ? 'No rows match "$rowSearch".'
                      : _rText(emptyState['message']) ??
                            'The selected filters returned no rows.',
                  icon: Icons.inbox_rounded,
                )
              else if (!showTable)
                for (final row in filteredRows)
                  _buildRowCard(theme, columns, row)
              else
                MemberSheetPanel(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: DataTable(
                      columns: columns
                          .map((column) => DataColumn(label: Text(column)))
                          .toList(),
                      rows: filteredRows
                          .map(
                            (row) => DataRow(
                              cells: row
                                  .map((cell) => DataCell(Text(cell)))
                                  .toList(),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHighlightGrid(
    List<Map<String, dynamic>> cards,
    Color accent,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth < 320 ? 1 : 2;
        const gap = 10.0;
        final width = (constraints.maxWidth - (gap * (cols - 1))) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards)
              SizedBox(
                width: width,
                child: _HighlightTile(
                  label: _rText(card['label']) ?? 'Metric',
                  value: _rText(card['value']) ?? '--',
                  caption: _rText(card['hint']),
                  accent: accent,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildRowCard(
    TextTheme theme,
    List<String> columns,
    List<String> row,
  ) {
    String colLabel(int index) =>
        index < columns.length ? columns[index] : 'Field ${index + 1}';

    final primaryValue = row.isNotEmpty ? row[0] : 'Row';
    final badgeValue = row.length >= 2 ? row.last : null;
    final detailIndices = <int>[
      for (var i = 1; i < row.length; i++) i,
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: primaryValue,
        subtitle: columns.isNotEmpty ? columns[0] : null,
        icon: _reportIcon(_reportKey),
        badge: StatusBadge(
          label: badgeValue ?? 'Entry',
          color: badgeValue == null
              ? AppColors.primary
              : _rowBadgeColor(badgeValue),
        ),
        onTap: () => _openRowDetailSheet(columns, row),
        details: detailIndices.isEmpty
            ? Text(primaryValue, style: theme.bodyMedium)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  for (var idx = 0; idx < detailIndices.length; idx += 2) ...[
                    if (idx > 0)
                      const Divider(height: 1, color: AppColors.stroke),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _rowMetric(
                            theme,
                            colLabel(detailIndices[idx]),
                            row[detailIndices[idx]],
                          ),
                          if (idx + 1 < detailIndices.length) ...[
                            const VerticalDivider(
                              width: 1,
                              color: AppColors.stroke,
                            ),
                            const SizedBox(width: 12),
                            _rowMetric(
                              theme,
                              colLabel(detailIndices[idx + 1]),
                              row[detailIndices[idx + 1]],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _rowMetric(TextTheme theme, String label, String value) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.titleSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  Color _rowBadgeColor(String raw) {
    final lower = raw.toLowerCase();
    if (lower == 'active' || lower == 'paid' || lower == 'completed' || lower == 'converted') {
      return AppColors.success;
    }
    if (lower == 'overdue' || lower == 'expired' || lower == 'inactive' || lower == 'failed') {
      return AppColors.error;
    }
    if (lower == 'pending' || lower == 'partial' || lower == 'expiring soon') {
      return AppColors.warning;
    }
    return AppColors.primary;
  }
}

class _ReportSeriesConfig {
  const _ReportSeriesConfig({
    required this.id,
    required this.tabLabel,
    required this.tabIcon,
    required this.chartTitle,
    required this.chartSubtitle,
    required this.summaryBadgeLabel,
    required this.summaryBadgeColor,
    required this.accentColor,
    required this.points,
    this.unit = '',
    this.unitPrefix = '',
    required this.emptyMessage,
  });

  final String id;
  final String tabLabel;
  final IconData tabIcon;
  final String chartTitle;
  final String chartSubtitle;
  final String summaryBadgeLabel;
  final Color summaryBadgeColor;
  final Color accentColor;
  final List<MetricChartPoint> points;
  final String unit;
  final String unitPrefix;
  final String emptyMessage;
}

class _ReportTabbedTrendCard extends StatefulWidget {
  const _ReportTabbedTrendCard({
    super.key,
    required this.periodLabel,
    required this.series,
  });

  final String periodLabel;
  final List<_ReportSeriesConfig> series;

  @override
  State<_ReportTabbedTrendCard> createState() => _ReportTabbedTrendCardState();
}

class _ReportTabbedTrendCardState extends State<_ReportTabbedTrendCard> {
  int _selectedIndex = 0;

  @override
  void didUpdateWidget(covariant _ReportTabbedTrendCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedIndex >= widget.series.length) {
      _selectedIndex = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.series.isEmpty) return const SizedBox.shrink();
    final safeIndex = _selectedIndex.clamp(0, widget.series.length - 1);
    final activeSeries = widget.series[safeIndex];

    return MemberSheetPanel(
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.series.length > 1) ...[
              AtlasPillTabBar(
                surface: AppColors.surfaceMuted,
                borderColor: AppColors.stroke,
                expand: true,
                children: [
                  for (var index = 0; index < widget.series.length; index++)
                    AtlasPillTab(
                      label: widget.series[index].tabLabel,
                      icon: widget.series[index].tabIcon,
                      active: safeIndex == index,
                      compact: true,
                      activeColor: AppColors.primary,
                      activeBorderColor: AppColors.primaryBright,
                      inactiveColor: AppColors.textSecondary,
                      onTap: () => setState(() => _selectedIndex = index),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    widget.periodLabel,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StatusBadge(
                  label: activeSeries.summaryBadgeLabel,
                  color: activeSeries.summaryBadgeColor,
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, color: AppColors.stroke),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: MetricTrendChart(
                key: ValueKey<String>(activeSeries.id),
                embedded: true,
                title: activeSeries.chartTitle,
                subtitle: activeSeries.chartSubtitle,
                points: activeSeries.points,
                accentColor: activeSeries.accentColor,
                unit: activeSeries.unit,
                unitPrefix: activeSeries.unitPrefix,
                emptyMessage: activeSeries.emptyMessage,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightTile extends StatelessWidget {
  const _HighlightTile({
    required this.label,
    required this.value,
    this.caption,
    this.accent = AppColors.primary,
  });

  final String label;
  final String value;
  final String? caption;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Row(
            children: [
              Container(
                width: 3,
                height: 12,
                decoration: BoxDecoration(
                  color: accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.bodySmall?.copyWith(color: AppColors.textMuted),
                ),
              ),
            ],
          ),
          Text(
            value,
            style: theme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (caption != null)
            Text(
              caption!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.labelSmall?.copyWith(color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}

class _ReportDetailRow extends StatelessWidget {
  const _ReportDetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 2, child: Text(label, style: theme.bodySmall)),
        const SizedBox(width: 12),
        Expanded(
          flex: 3,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: theme.titleSmall?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

IconData _reportIcon(String key) => switch (key) {
  'revenue' => Icons.payments_outlined,
  'dues' => Icons.receipt_long_outlined,
  'memberships' => Icons.card_membership_outlined,
  'attendance' => Icons.how_to_reg_outlined,
  'trainers' => Icons.fitness_center_rounded,
  'custom-fees' => Icons.price_change_outlined,
  'leads' => Icons.person_search_outlined,
  'inactive-members' => Icons.person_off_outlined,
  'branch-comparison' => Icons.storefront_outlined,
  _ => Icons.analytics_outlined,
};

Map<String, dynamic> _rMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _rInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String? _rText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _formatRupees(double value) => NumberFormat.currency(
  locale: 'en_IN',
  symbol: '₹',
  decimalDigits: value == value.truncateToDouble() ? 0 : 2,
).format(value);
