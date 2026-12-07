import 'package:gym_flutter_core/india_time.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'team_roster_summary.dart';
import 'member_task_sheet.dart';

String _formatCurrency(Object? raw) {
  final value = raw is num
      ? raw.toDouble()
      : double.tryParse(raw?.toString() ?? '') ?? 0;
  final formatter = NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.roundToDouble() ? 0 : 2,
  );
  return formatter.format(value);
}

double _asDouble(Object? raw) {
  if (raw is num) return raw.toDouble();
  return double.tryParse(raw?.toString() ?? '') ?? 0;
}

int? _asInt(Object? raw) {
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '');
}

String _label(String raw) => raw
    .replaceAll('_', ' ')
    .split(' ')
    .where((word) => word.isNotEmpty)
    .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
    .join(' ');

String _normalizeWorkerType(Object? raw) {
  final text = (raw?.toString() ?? '').trim().toLowerCase();
  if (text.contains('trainer')) return 'trainer';
  return 'staff';
}

class CompensationWorkspace extends StatefulWidget {
  const CompensationWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<CompensationWorkspace> createState() => _CompensationWorkspaceState();
}

class _CompensationWorkspaceState extends State<CompensationWorkspace> {
  final _search = TextEditingController();
  late String _month;
  int? _branchId;
  int _tab = 0;
  int _request = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _month = DateFormat('yyyy-MM').format(indiaNow());
    _branchId = widget.repository.activeBranchId;
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _branches {
    final seen = <int>{};
    final result = <Map<String, dynamic>>[];
    final activeGymId = widget.repository.activeGymId;

    void addBranch(Map<dynamic, dynamic> raw, {Object? fallbackGymId}) {
      final map = Map<String, dynamic>.from(raw);
      map['gym_id'] ??= fallbackGymId;
      final gymId = _asInt(map['gym_id']);
      if (activeGymId != null && gymId != null && gymId != activeGymId) {
        return;
      }
      final id = _asInt(map['id']);
      if (id != null && seen.add(id)) {
        result.add(map);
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
    return result;
  }

  bool get _canManage {
    if (_data.containsKey('can_manage')) {
      return _data['can_manage'] == true;
    }
    return widget.appUser.activeRole == 'platform_admin' ||
        widget.appUser.activeRole == 'gym_owner' ||
        widget.appUser.activeRole == 'branch_manager' ||
        widget.appUser.hasAnyPermission(const [
          'payment.manage',
          'collect_payment',
          'compensation.manage',
          'payroll.manage',
          'finance.manage',
        ]);
  }

  String _resolveStatementWorkerType(Map<String, dynamic> stmt) {
    final direct =
        stmt['worker_type'] ?? stmt['role'] ?? (stmt['user'] as Map?)?['role'];
    if (direct != null && direct.toString().trim().isNotEmpty) {
      return direct.toString().trim();
    }
    final uid = _asInt(stmt['user_id'] ?? (stmt['user'] as Map?)?['id']);
    if (uid != null) {
      final profileMatch = _profiles
          .where(
            (p) => _asInt(p['user_id'] ?? (p['user'] as Map?)?['id']) == uid,
          )
          .firstOrNull;
      final fromProfile = profileMatch?['worker_type'] ?? profileMatch?['role'];
      if (fromProfile != null && fromProfile.toString().trim().isNotEmpty) {
        return fromProfile.toString().trim();
      }
      final teamMatch = _teamMembers
          .where((m) => _asInt(m['user_id'] ?? m['id']) == uid)
          .firstOrNull;
      final fromTeam =
          teamMatch?['worker_type'] ??
          teamMatch?['recipient_type'] ??
          teamMatch?['role'];
      if (fromTeam != null && fromTeam.toString().trim().isNotEmpty) {
        return fromTeam.toString().trim();
      }
    }
    return 'staff';
  }

  Map<String, dynamic> get _summary => Map<String, dynamic>.from(
    _data['summary'] as Map? ?? _data['overview'] as Map? ?? const {},
  );

  List<Map<String, dynamic>> get _statements =>
      (_data['statements'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  List<Map<String, dynamic>> get _profiles =>
      ((_data['profiles'] ?? _data['salary_profiles']) as List<dynamic>? ??
              const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  List<Map<String, dynamic>> get _earnings =>
      ((_data['earnings'] ?? _data['commission_earnings']) as List<dynamic>? ??
              const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  List<Map<String, dynamic>> get _teamMembers =>
      ((_data['team_members'] ?? _data['recipients']) as List<dynamic>? ??
              const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.repository.fetchCompensation(
        month: _month,
        branchId: _branchId,
      );
      if (!mounted || request != _request) return;
      setState(() => _data = data);
    } catch (error) {
      if (mounted && request == _request) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<String?> _pickMonth(BuildContext context, String month) async {
    final initial = DateFormat('yyyy-MM').parseStrict(month);
    final baseline = DateTime(2020, 1, 1);
    final horizon = indiaNow().add(const Duration(days: 730));
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initial,
      firstDate: initial.isBefore(baseline) ? initial : baseline,
      lastDate: initial.isAfter(horizon) ? initial : horizon,
      helpText: 'Choose a date in the payroll month',
    );
    return picked == null ? null : DateFormat('yyyy-MM').format(picked);
  }

  Future<void> _runMutation(
    Future<void> Function() action,
    String successMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(successMessage)));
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

  Future<void> _generateMonth() async {
    final month = _month;
    final label = _monthLabel;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => ConfirmationDialog(
        title: 'Generate payroll statements',
        message:
            'Generate statements for $label across all branches in this gym?',
        confirmLabel: 'Generate statements',
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runMutation(
      () => widget.repository.generatePayrollStatements(month),
      'Payroll statements generated for $label.',
    );
  }

  Future<void> _openStatementDetail(Map<String, dynamic> statement) async {
    final id = _asInt(statement['id']);
    if (id == null) return;
    final month = _monthLabel;
    var loadDetail = widget.repository.fetchPayrollStatementDetail(id);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) =>
            FutureBuilder<Map<String, dynamic>>(
              future: loadDetail,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const MemberTaskSheet(
                    title: 'Payroll statement',
                    sections: [LoadingState(label: 'Loading statement…')],
                  );
                }
                if (snapshot.hasError) {
                  return MemberTaskSheet(
                    title: 'Payroll statement',
                    sections: [
                      ErrorState(
                        message: userFacingError(snapshot.error!),
                        onRetry: () => setSheetState(() {
                          loadDetail = widget.repository
                              .fetchPayrollStatementDetail(id);
                        }),
                      ),
                    ],
                  );
                }
                return _statementBreakdown(
                  context,
                  statement,
                  snapshot.data!,
                  month,
                );
              },
            ),
      ),
    );
  }

  Widget _statementBreakdown(
    BuildContext sheetContext,
    Map<String, dynamic> statement,
    Map<String, dynamic> detail,
    String month,
  ) {
    final stmt = Map<String, dynamic>.from(
      detail['statement'] as Map? ?? detail,
    );
    final payments =
        ((detail['payments'] ?? stmt['payments']) as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
    final earnings =
        ((detail['earnings'] ?? stmt['earnings']) as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();

    return MemberTaskSheet(
      title:
          stmt['worker_name']?.toString() ??
          (stmt['user'] as Map?)?['name']?.toString() ??
          statement['worker_name']?.toString() ??
          'Payroll statement',
      sections: [
        Text(month, style: Theme.of(sheetContext).textTheme.bodyMedium),
        const SizedBox(height: 12),
        AdminMetricStrip(
          metrics: [
            (
              label: 'Fixed salary',
              value: _formatCurrency(
                stmt['salary_amount'] ??
                    stmt['fixed_salary'] ??
                    stmt['base_salary'] ??
                    statement['salary_amount'] ??
                    statement['fixed_salary'] ??
                    statement['base_salary'],
              ),
            ),
            (
              label: 'Commission',
              value: _formatCurrency(
                stmt['commission_amount'] ??
                    stmt['earned_commission'] ??
                    statement['commission_amount'],
              ),
            ),
            (
              label: 'Net payable',
              value: _formatCurrency(
                stmt['net_payable_amount'] ??
                    stmt['net_payable'] ??
                    stmt['total_payable'] ??
                    statement['net_payable_amount'] ??
                    statement['net_payable'] ??
                    statement['total_payable'],
              ),
            ),
            (
              label: 'Paid',
              value: _formatCurrency(
                stmt['paid_amount'] ?? stmt['paid'] ?? statement['paid_amount'],
              ),
            ),
            (
              label: 'Balance',
              value: _formatCurrency(
                stmt['remaining_amount'] ??
                    stmt['balance_due'] ??
                    stmt['balance'] ??
                    statement['remaining_amount'],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Commission earnings (${earnings.length})',
          style: Theme.of(sheetContext).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (earnings.isEmpty)
          Text(
            'No commission items attached to this statement.',
            style: Theme.of(sheetContext).textTheme.bodySmall,
          )
        else
          ...earnings.map((earning) {
            final membershipMap = earning['membership'] as Map?;
            final memberName =
                (membershipMap?['member'] as Map?)?['name']?.toString() ??
                earning['member_name']?.toString() ??
                (earning['member'] as Map?)?['name']?.toString();
            final planName =
                ((membershipMap?['membership_plan'] ??
                            membershipMap?['membershipPlan'])
                        as Map?)?['name']
                    ?.toString() ??
                earning['plan_name']?.toString() ??
                (earning['membership_plan'] as Map?)?['name']?.toString() ??
                membershipMap?['plan_name']?.toString();
            final category =
                ((earning['allocation'] as Map?)?['category'] ??
                        earning['category'] ??
                        'pt')
                    .toString();

            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: PremiumCard(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            memberName ??
                                earning['description']?.toString() ??
                                'Commission item',
                            style: Theme.of(sheetContext).textTheme.titleSmall,
                          ),
                          Text(
                            [
                              if (planName != null &&
                                  planName.trim().isNotEmpty)
                                planName.trim(),
                              category.toUpperCase(),
                              prettyDate(
                                earning['earned_at'] ?? earning['created_at'],
                              ),
                            ].join(' · '),
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _formatCurrency(
                        earning['amount'] ?? earning['commission_amount'],
                      ),
                      style: Theme.of(sheetContext).textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Recorded payouts (${payments.length})',
          style: Theme.of(sheetContext).textTheme.titleMedium,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (payments.isEmpty)
          Text(
            'No payouts recorded yet.',
            style: Theme.of(sheetContext).textTheme.bodySmall,
          )
        else
          ...payments.map(
            (payment) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: PremiumCard(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (payment['payment_mode']?.toString() ?? 'cash')
                                .toUpperCase(),
                            style: Theme.of(sheetContext).textTheme.titleSmall,
                          ),
                          Text(
                            [
                              prettyDate(
                                payment['paid_at'] ?? payment['created_at'],
                              ),
                              if ((payment['reference']?.toString() ?? '')
                                  .trim()
                                  .isNotEmpty)
                                'Ref: ${payment['reference']}',
                              if ((payment['notes']?.toString() ?? '')
                                  .trim()
                                  .isNotEmpty)
                                payment['notes'].toString(),
                            ].join(' · '),
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      _formatCurrency(payment['amount']),
                      style: Theme.of(sheetContext).textTheme.titleSmall
                          ?.copyWith(
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _openPayoutSheet(Map<String, dynamic> statement) async {
    final id = _asInt(statement['id']);
    if (id == null) return;
    final netPayable = _asDouble(
      statement['net_payable_amount'] ??
          statement['net_payable'] ??
          statement['total_payable'],
    );
    final paid = _asDouble(statement['paid_amount'] ?? statement['paid']);
    final remaining = _asDouble(
      statement['remaining_amount'] ??
          statement['balance_due'] ??
          statement['balance'] ??
          max(0.0, netPayable - paid),
    );

    final formKey = GlobalKey<FormState>();
    final amountController = TextEditingController(
      text: remaining > 0 ? remaining.toStringAsFixed(2) : '',
    );
    final referenceController = TextEditingController();
    final paidAtController = TextEditingController(
      text: DateFormat('yyyy-MM-dd').format(indiaNow()),
    );
    final notesController = TextEditingController();
    var paymentMode = 'upi';
    var saving = false;
    String? saveError;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          amountController,
          referenceController,
          paidAtController,
          notesController,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) => MemberTaskSheet(
            busy: saving,
            formKey: formKey,
            title: 'Record payout',
            sections: [
              MemberSheetPanel(
                title:
                    statement['worker_name']?.toString() ??
                    (statement['user'] as Map?)?['name']?.toString() ??
                    'Team member',
                child: Text('Remaining balance ${_formatCurrency(remaining)}'),
              ),
              const SizedBox(height: AppSpacing.md),
              if (saveError case final message?) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              MemberSheetPanel(
                title: 'Payment details',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextFormField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Payout amount (Rs) *',
                      ),
                      validator: (value) {
                        final parsed = double.tryParse(value?.trim() ?? '');
                        if (parsed == null || !parsed.isFinite || parsed <= 0) {
                          return 'Enter a valid payout amount';
                        }
                        if (remaining > 0 && parsed > remaining + 0.01) {
                          return 'Exceeds remaining balance';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    DropdownButtonFormField<String>(
                      initialValue: paymentMode,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Payment mode',
                      ),
                      items: const [
                        DropdownMenuItem(value: 'cash', child: Text('Cash')),
                        DropdownMenuItem(value: 'upi', child: Text('UPI')),
                        DropdownMenuItem(value: 'card', child: Text('Card')),
                        DropdownMenuItem(
                          value: 'bank',
                          child: Text('Bank transfer'),
                        ),
                      ],
                      onChanged: (value) =>
                          setSheetState(() => paymentMode = value ?? 'cash'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: paidAtController,
                      readOnly: true,
                      onTap: () async {
                        final picked = await showDatePicker(
                          currentDate: indiaToday(),
                          context: context,
                          initialDate:
                              tryParseIndiaDate(paidAtController.text) ??
                              indiaNow(),
                          firstDate: DateTime(2020, 1, 1),
                          lastDate: indiaNow().add(
                            const Duration(days: 365),
                          ),
                        );
                        if (picked != null && context.mounted) {
                          setSheetState(() {
                            paidAtController.text = DateFormat(
                              'yyyy-MM-dd',
                            ).format(picked);
                          });
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'Paid at (YYYY-MM-DD) *',
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.calendar_today_rounded),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              currentDate: indiaToday(),
                              context: context,
                              initialDate:
                                  tryParseIndiaDate(paidAtController.text) ??
                                  indiaNow(),
                              firstDate: DateTime(2020, 1, 1),
                              lastDate: indiaNow().add(
                                const Duration(days: 365),
                              ),
                            );
                            if (picked != null) {
                              setSheetState(() {
                                paidAtController.text = DateFormat(
                                  'yyyy-MM-dd',
                                ).format(picked);
                              });
                            }
                          },
                        ),
                      ),
                      validator: (value) =>
                          RegExp(
                            r'^\d{4}-\d{2}-\d{2}$',
                          ).hasMatch(value?.trim() ?? '')
                          ? null
                          : 'Use YYYY-MM-DD',
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    TextFormField(
                      controller: referenceController,
                      decoration: const InputDecoration(
                        labelText: 'Transaction reference (optional)',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: notesController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
              ),
            ],
            footer: GradientButton(
              label: saving ? 'Recording...' : 'Record payout',
              icon: Icons.check_circle_outline_rounded,
              loading: saving,
              expanded: true,
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setSheetState(() {
                        saving = true;
                        saveError = null;
                      });
                      try {
                        await widget.repository.payPayrollStatement(id, {
                          'amount': double.parse(amountController.text.trim()),
                          'payment_mode': paymentMode,
                          if (referenceController.text.trim().isNotEmpty)
                            'reference': referenceController.text.trim(),
                          'paid_at': paidAtController.text.trim(),
                          if (notesController.text.trim().isNotEmpty)
                            'notes': notesController.text.trim(),
                        });
                        if (context.mounted) {
                          Navigator.of(context).pop(true);
                        }
                      } catch (error) {
                        if (context.mounted) {
                          setSheetState(() {
                            saveError = userFacingError(error);
                            saving = false;
                          });
                        }
                      }
                    },
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Payout recorded.')));
      await _load();
    }
  }

  Future<void> _openProfileSheet([Map<String, dynamic>? existing]) async {
    var members = _teamMembers;
    if (members.isEmpty) {
      try {
        members = await widget.repository.fetchCommissionRecipients(
          branchId: _branchId,
        );
      } catch (_) {}
    }
    if (!mounted) return;

    final formKey = GlobalKey<FormState>();
    int? selectedUserId = _asInt(
      existing?['user_id'] ?? (existing?['user'] as Map?)?['id'],
    );
    var workerType = _normalizeWorkerType(
      existing?['worker_type'] ?? existing?['role'] ?? 'trainer',
    );
    int? branchId = existing == null
        ? _branchId
        : _asInt(existing['branch_id'] ?? (existing['branch'] as Map?)?['id']);
    final salaryController = TextEditingController(
      text: existing != null
          ? (existing['monthly_salary'] ?? existing['fixed_salary'] ?? '')
                .toString()
          : '',
    );
    final payoutDayController = TextEditingController(
      text: (_asInt(existing?['payout_day']) ?? 5).toString(),
    );
    final effectiveFromController = TextEditingController(
      text:
          existing?['effective_from']?.toString().split('T').first ??
          DateFormat('yyyy-MM-dd').format(indiaNow()),
    );
    final effectiveUntilController = TextEditingController(
      text: existing?['effective_until']?.toString().split('T').first ?? '',
    );
    var isActive = existing == null
        ? true
        : (existing['is_active'] == true || existing['status'] == 'active');
    var saving = false;
    String? saveError;

    final branches = _branches;
    if (branchId != null && !branches.any((b) => _asInt(b['id']) == branchId)) {
      branchId = null;
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      isDismissible: false,
      enableDrag: false,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          salaryController,
          payoutDayController,
          effectiveFromController,
          effectiveUntilController,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) => MemberTaskSheet(
            busy: saving,
            formKey: formKey,
            title: existing == null
                ? 'Add salary profile'
                : 'Edit salary profile',
            sections: [
              if (saveError case final message?) ...[
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              MemberSheetPanel(
                title: 'Team assignment',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<int>(
                      initialValue:
                          members.any(
                            (m) =>
                                _asInt(m['user_id'] ?? m['id']) ==
                                selectedUserId,
                          )
                          ? selectedUserId
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Team member *',
                      ),
                      items: members
                          .map((member) {
                            final uid = _asInt(
                              member['user_id'] ?? member['id'],
                            );
                            if (uid == null) return null;
                            final role =
                                member['worker_type'] ??
                                member['role'] ??
                                'staff';
                            return DropdownMenuItem<int>(
                              value: uid,
                              child: Text(
                                '${member['name'] ?? 'Team member'} ($role)',
                              ),
                            );
                          })
                          .whereType<DropdownMenuItem<int>>()
                          .toList(),
                      validator: (value) =>
                          value == null ? 'Select a team member' : null,
                      onChanged: (value) {
                        final match = members
                            .where(
                              (m) => _asInt(m['user_id'] ?? m['id']) == value,
                            )
                            .firstOrNull;
                        setSheetState(() {
                          selectedUserId = value;
                          if (match != null) {
                            workerType = _normalizeWorkerType(
                              match['worker_type'] ?? match['role'],
                            );
                            final memberBranch = _asInt(match['branch_id']);
                            if (memberBranch != null &&
                                branches.any(
                                  (b) => _asInt(b['id']) == memberBranch,
                                )) {
                              branchId = memberBranch;
                            }
                          }
                        });
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    _fieldPair(
                      DropdownButtonFormField<String>(
                        key: ValueKey(workerType),
                        initialValue: workerType,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Worker type',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'trainer',
                            child: Text('Trainer'),
                          ),
                          DropdownMenuItem(
                            value: 'staff',
                            child: Text('Staff'),
                          ),
                        ],
                        onChanged: (value) => setSheetState(
                          () => workerType = value ?? 'trainer',
                        ),
                      ),
                      DropdownButtonFormField<int?>(
                        key: ValueKey(branchId),
                        initialValue: branchId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Branch'),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('All branches'),
                          ),
                          ...branches.map(
                            (b) => DropdownMenuItem<int?>(
                              value: _asInt(b['id']),
                              child: Text(b['name']?.toString() ?? 'Branch'),
                            ),
                          ),
                        ],
                        onChanged: (value) =>
                            setSheetState(() => branchId = value),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MemberSheetPanel(
                title: 'Salary and schedule',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _fieldPair(
                      TextFormField(
                        controller: salaryController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Monthly salary (Rs) *',
                        ),
                        validator: (value) {
                          final parsed = double.tryParse(value?.trim() ?? '');
                          if (parsed == null ||
                              !parsed.isFinite ||
                              parsed < 0) {
                            return 'Enter valid salary';
                          }
                          return null;
                        },
                      ),
                      TextFormField(
                        controller: payoutDayController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Payout day (1-28) *',
                        ),
                        validator: (value) {
                          final day = int.tryParse(value?.trim() ?? '');
                          if (day == null || day < 1 || day > 28) {
                            return 'Enter 1 to 28';
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        Future<void> pickEffectiveFrom() async {
                          final picked = await showDatePicker(
                            currentDate: indiaToday(),
                            context: context,
                            initialDate:
                                tryParseIndiaDate(
                                  effectiveFromController.text,
                                ) ??
                                indiaNow(),
                            firstDate: DateTime(2020, 1, 1),
                            lastDate: indiaNow().add(
                              const Duration(days: 730),
                            ),
                          );
                          if (picked != null && context.mounted) {
                            setSheetState(() {
                              effectiveFromController.text = DateFormat(
                                'yyyy-MM-dd',
                              ).format(picked);
                            });
                          }
                        }

                        Future<void> pickEffectiveUntil() async {
                          final fromDate = tryParseIndiaDate(
                            effectiveFromController.text.trim(),
                          );
                          final initialRaw =
                              tryParseIndiaDate(
                                effectiveUntilController.text,
                              ) ??
                              fromDate ??
                              indiaNow();
                          final firstDate = fromDate ?? DateTime(2020, 1, 1);
                          final initialDate = initialRaw.isBefore(firstDate)
                              ? firstDate
                              : initialRaw;
                          final picked = await showDatePicker(
                            currentDate: indiaToday(),
                            context: context,
                            initialDate: initialDate,
                            firstDate: firstDate,
                            lastDate: indiaNow().add(
                              const Duration(days: 1825),
                            ),
                          );
                          if (picked != null && context.mounted) {
                            setSheetState(() {
                              effectiveUntilController.text = DateFormat(
                                'yyyy-MM-dd',
                              ).format(picked);
                            });
                          }
                        }

                        final fromField = TextFormField(
                          controller: effectiveFromController,
                          readOnly: true,
                          onTap: pickEffectiveFrom,
                          decoration: InputDecoration(
                            labelText: 'Effective from *',
                            hintText: 'YYYY-MM-DD',
                            suffixIcon: IconButton(
                              icon: const Icon(Icons.calendar_today_rounded),
                              onPressed: pickEffectiveFrom,
                            ),
                          ),
                          validator: (value) =>
                              RegExp(
                                r'^\d{4}-\d{2}-\d{2}$',
                              ).hasMatch(value?.trim() ?? '')
                              ? null
                              : 'Use YYYY-MM-DD',
                        );

                        final untilField = TextFormField(
                          controller: effectiveUntilController,
                          readOnly: true,
                          onTap: pickEffectiveUntil,
                          decoration: InputDecoration(
                            labelText: 'Effective until (optional)',
                            hintText: 'YYYY-MM-DD',
                            suffixIcon: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (effectiveUntilController.text
                                    .trim()
                                    .isNotEmpty)
                                  IconButton(
                                    tooltip: 'Clear date',
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 18,
                                    ),
                                    onPressed: () => setSheetState(
                                      effectiveUntilController.clear,
                                    ),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.event_rounded),
                                  onPressed: pickEffectiveUntil,
                                ),
                              ],
                            ),
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return null;
                            if (!RegExp(
                              r'^\d{4}-\d{2}-\d{2}$',
                            ).hasMatch(text)) {
                              return 'Use YYYY-MM-DD';
                            }
                            final untilDate = tryParseIndiaDate(text);
                            final fromDate = tryParseIndiaDate(
                              effectiveFromController.text.trim(),
                            );
                            if (untilDate != null &&
                                fromDate != null &&
                                untilDate.isBefore(fromDate)) {
                              return 'Must be on or after start date';
                            }
                            return null;
                          },
                        );

                        if (constraints.maxWidth <
                            MediaQuery.textScalerOf(context).scale(420)) {
                          return Column(
                            children: [
                              fromField,
                              const SizedBox(height: AppSpacing.sm),
                              untilField,
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: fromField),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(child: untilField),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active salary profile'),
                subtitle: const Text(
                  'Included when generating monthly payroll statements.',
                ),
                value: isActive,
                onChanged: (value) => setSheetState(() => isActive = value),
              ),
            ],
            footer: GradientButton(
              label: saving ? 'Saving...' : 'Save salary profile',
              icon: Icons.save_rounded,
              loading: saving,
              expanded: true,
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setSheetState(() {
                        saving = true;
                        saveError = null;
                      });
                      try {
                        await widget.repository.saveCompensationProfile({
                          if (existing?['id'] != null) 'id': existing!['id'],
                          'user_id': selectedUserId,
                          'worker_type': workerType,
                          'branch_id': branchId,
                          'monthly_salary': double.parse(
                            salaryController.text.trim(),
                          ),
                          'payout_day': int.parse(
                            payoutDayController.text.trim(),
                          ),
                          'effective_from': effectiveFromController.text.trim(),
                          'effective_until':
                              effectiveUntilController.text.trim().isEmpty
                              ? null
                              : effectiveUntilController.text.trim(),
                          'is_active': isActive,
                        });
                        if (context.mounted) {
                          Navigator.of(context).pop(true);
                        }
                      } catch (error) {
                        if (context.mounted) {
                          setSheetState(() {
                            saveError = userFacingError(error);
                            saving = false;
                          });
                        }
                      }
                    },
            ),
          ),
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Salary profile saved.')));
      await _load();
    }
  }

  Widget _fieldPair(
    Widget first,
    Widget second, {
    double minimumRowWidth = 420,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = AppSpacing.sm;
      final sideBySide =
          constraints.maxWidth >=
          MediaQuery.textScalerOf(context).scale(minimumRowWidth);
      if (sideBySide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: gap),
            Expanded(child: second),
          ],
        );
      }
      return Column(spacing: gap, children: [first, second]);
    },
  );

  String get _monthLabel => _displayMonth(_month);

  String _displayMonth(String month) =>
      DateFormat.yMMMM().format(DateFormat('yyyy-MM').parseStrict(month));

  String get _branchLabel {
    if (_branchId == null) return 'All branches';
    return _branches
            .where((branch) => _asInt(branch['id']) == _branchId)
            .firstOrNull?['name']
            ?.toString() ??
        'Selected branch';
  }

  Future<void> _openFilters() async {
    FocusScope.of(context).unfocus();
    var month = _month;
    var branchId = _branchId;
    final branches = _branches;
    final defaultBranchId = widget.repository.activeBranchId;
    final result = await showModalBottomSheet<({String month, int? branchId})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          void shiftMonth(int offset) {
            final date = DateFormat('yyyy-MM').parseStrict(month);
            setSheetState(() {
              month = DateFormat(
                'yyyy-MM',
              ).format(DateTime(date.year, date.month + offset));
            });
          }

          return FitModalSurface(
            title: 'Payroll filters',
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MemberSheetPanel(
                    title: 'Payroll month',
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Previous month',
                          onPressed: () => shiftMonth(-1),
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: TextButton(
                            onPressed: () async {
                              final picked = await _pickMonth(context, month);
                              if (picked != null && context.mounted) {
                                setSheetState(() => month = picked);
                              }
                            },
                            child: Text(
                              _displayMonth(month),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Next month',
                          onPressed: () => shiftMonth(1),
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                  ),
                  if (branches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      key: ValueKey(branchId),
                      initialValue: branchId ?? 0,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Branch',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      items: [
                        if (defaultBranchId == null)
                          const DropdownMenuItem(
                            value: 0,
                            child: Text('All branches'),
                          ),
                        if (branchId != null &&
                            !branches.any(
                              (branch) => _asInt(branch['id']) == branchId,
                            ))
                          DropdownMenuItem(
                            value: branchId,
                            child: const Text('Selected branch'),
                          ),
                        for (final branch in branches)
                          DropdownMenuItem(
                            value: _asInt(branch['id']),
                            child: Text(
                              branch['name']?.toString() ?? 'Branch',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) => setSheetState(
                        () => branchId = value == 0 ? null : value,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _fieldPair(
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => setSheetState(() {
                        month = DateFormat('yyyy-MM').format(indiaNow());
                        branchId = defaultBranchId;
                      }),
                      child: const Text('Clear filters'),
                    ),
                    GradientButton(
                      label: 'Apply filters',
                      icon: Icons.check_rounded,
                      expanded: true,
                      onPressed: () => Navigator.of(
                        sheetContext,
                      ).pop((month: month, branchId: branchId)),
                    ),
                    minimumRowWidth: 300,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted ||
        result == null ||
        (result.month == _month && result.branchId == _branchId)) {
      return;
    }
    setState(() {
      _month = result.month;
      _branchId = result.branchId;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final (title, all, card, emptyTitle, emptyMessage, icon) = switch (_tab) {
      0 => (
        'Payroll statements',
        _statements,
        _statementCard,
        'No payroll statements',
        _canManage
            ? 'Generate statements for this month to review salaries and commissions.'
            : 'Statements for this month will appear here.',
        Icons.receipt_long_outlined,
      ),
      1 => (
        'Salary profiles',
        _profiles,
        _profileCard,
        'No salary profiles',
        _canManage
            ? 'Add a salary profile for a trainer or staff member.'
            : 'Salary profiles for this branch will appear here.',
        Icons.badge_outlined,
      ),
      _ => (
        'Commission audit',
        _earnings,
        _commissionCard,
        'No commissions this month',
        'Earned PT and sales commissions will appear here.',
        Icons.trending_up_rounded,
      ),
    };
    final records = query.isEmpty
        ? all
        : all.where((record) => _matchesSearch(record, query)).toList();
    final theme = Theme.of(context).textTheme;
    final filtersApplied =
        _branchId != widget.repository.activeBranchId ||
        _month != DateFormat('yyyy-MM').format(indiaNow());

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildPayrollSummary(),
                  const Divider(height: 1, color: AppColors.stroke),
                  const SizedBox(height: 12),
                  if (!_loading &&
                      _error == null &&
                      _canManage &&
                      _tab != 2) ...[
                    GradientButton(
                      label: _tab == 0
                          ? 'Generate statements'
                          : 'Add salary profile',
                      icon: _tab == 0
                          ? Icons.receipt_long_outlined
                          : Icons.person_add_alt_1_rounded,
                      loading: _busy,
                      expanded: true,
                      onPressed: _busy
                          ? null
                          : _tab == 0
                          ? _generateMonth
                          : () => _openProfileSheet(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  AtlasPillTabBar(
                    surface: AppColors.surfaceOverlay,
                    borderColor: AppColors.stroke,
                    expand: true,
                    children: [
                      _payrollTab(0, 'Statements'),
                      _payrollTab(1, 'Salary Profiles'),
                      _payrollTab(2, 'Commission Audit'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: Text(title, style: theme.titleLarge)),
                      if (!_loading && _error == null)
                        Text('${records.length}', style: theme.bodySmall),
                    ],
                  ),
                  if (_branchId != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_branchLabel, style: theme.bodySmall),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon: const Icon(Icons.search_rounded),
                            hintText: _tab == 2
                                ? 'Search recipient, member, or plan'
                                : 'Search team members',
                            suffixIcon: _search.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear payroll search',
                                    onPressed: () => setState(_search.clear),
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (!_busy)
                        AdminHeaderActionButton(
                          icon: filtersApplied
                              ? Icons.filter_alt_rounded
                              : Icons.tune_rounded,
                          tooltip: filtersApplied
                              ? 'Payroll filters applied'
                              : 'Payroll filters',
                          onTap: _openFilters,
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
            if (_loading)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading payroll…'),
              )
            else if (_error case final error?)
              SliverToBoxAdapter(
                child: ErrorState(message: error, onRetry: _load),
              )
            else
              _buildRecords(
                records,
                empty: EmptyState(
                  title: query.isEmpty ? emptyTitle : 'No matching records',
                  message: query.isEmpty
                      ? emptyMessage
                      : 'Try a different search.',
                  icon: icon,
                ),
                card: card,
              ),
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
          ],
        ),
      ),
    );
  }

  bool _matchesSearch(Map<String, dynamic> record, String query) {
    final membership = record['membership'] as Map?;
    final plan =
        (membership?['membership_plan'] ?? membership?['membershipPlan'])
            as Map?;
    return [
      record['worker_name'],
      record['worker_type'],
      record['role'],
      (record['user'] as Map?)?['name'],
      record['recipient_name'],
      (record['recipient'] as Map?)?['name'],
      record['member_name'],
      ((membership?['member'] ?? record['member']) as Map?)?['name'],
      record['plan_name'],
      plan?['name'] ?? (record['membership_plan'] as Map?)?['name'],
      membership?['plan_name'],
      record['branch_name'] ?? (record['branch'] as Map?)?['name'],
    ].whereType<Object>().any(
      (value) => value.toString().toLowerCase().contains(query),
    );
  }

  AtlasPillTab _payrollTab(int index, String title) => AtlasPillTab(
    label: title,
    active: _tab == index,
    onTap: () => setState(() => _tab = index),
    activeColor: AppColors.primary,
    activeBorderColor: AppColors.primaryBright,
    inactiveColor: AppColors.textSecondary,
    compact: true,
  );

  Widget _buildPayrollSummary() {
    final summary = _loading || _error != null
        ? const <String, dynamic>{}
        : _summary;
    String? amount(Object? value) =>
        value == null ? null : _formatCurrency(value);
    final metrics = switch (_tab) {
      1 => {
        'Fixed salaries': amount(
          summary['salary_commitment'] ?? summary['fixed_salary_total'],
        ),
        'Active profiles':
            summary['active_profiles'] ?? summary['active_profiles_count'],
      },
      2 => {
        'Earned commission': amount(
          summary['earned_commission'] ?? summary['commission_total'],
        ),
        'Not yet in payroll': amount(summary['unprocessed_commission']),
      },
      _ => {
        'Net payable': amount(
          summary['net_payable'] ?? summary['total_payable'],
        ),
        'Paid': amount(
          summary['paid'] ?? summary['paid_total'] ?? summary['total_paid'],
        ),
        'Remaining': amount(
          summary['remaining'] ??
              summary['balance_due'] ??
              summary['remaining_total'],
        ),
      },
    };
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(_monthLabel, style: text.titleMedium),
        ),
        TeamRosterSummary(metrics: metrics, valueStyle: text.titleMedium),
      ],
    );
  }

  Widget _buildRecords(
    List<Map<String, dynamic>> items, {
    required Widget empty,
    required Widget Function(Map<String, dynamic>) card,
  }) => items.isEmpty
      ? SliverToBoxAdapter(child: empty)
      : SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: card(items[index]),
          ),
        );

  Widget _statementCard(Map<String, dynamic> statement) {
    final name =
        statement['worker_name']?.toString() ??
        (statement['user'] as Map?)?['name']?.toString() ??
        'Team member';
    final salary =
        statement['salary_amount'] ??
        statement['fixed_salary'] ??
        statement['base_salary'];
    final commission =
        statement['commission_amount'] ??
        statement['earned_commission'] ??
        statement['commission'];
    final payable = _asDouble(
      statement['net_payable_amount'] ??
          statement['net_payable'] ??
          statement['total_payable'],
    );
    final paid = _asDouble(statement['paid_amount'] ?? statement['paid']);
    final balance = _asDouble(
      statement['remaining_amount'] ??
          statement['balance_due'] ??
          statement['balance'] ??
          max(0.0, payable - paid),
    );
    final hasId = _asInt(statement['id']) != null;
    return AttendanceEntryCard(
      title: name,
      subtitle: _label(_resolveStatementWorkerType(statement)),
      icon: Icons.receipt_long_outlined,
      leading: AttendanceMemberAvatar(
        member: Map<String, dynamic>.from(
          statement['user'] as Map? ?? const {},
        ),
        name: name,
      ),
      badge: StatusBadge(
        label: _label(statement['status']?.toString() ?? 'pending'),
      ),
      onTap: hasId ? () => _openStatementDetail(statement) : null,
      details: AdminMetricStrip(
        metrics: [
          (label: 'Net payable', value: _formatCurrency(payable)),
          (label: 'Paid', value: _formatCurrency(paid)),
          (label: 'Balance', value: _formatCurrency(balance)),
          (label: 'Fixed salary', value: _formatCurrency(salary)),
          (label: 'Commission', value: _formatCurrency(commission)),
        ],
      ),
      actions: hasId
          ? Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () => _openStatementDetail(statement),
                  child: const Text('View statement'),
                ),
                if (balance > 0.009 && _canManage)
                  TextButton.icon(
                    onPressed: _busy ? null : () => _openPayoutSheet(statement),
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Record payout'),
                  ),
              ],
            )
          : null,
    );
  }

  Widget _profileCard(Map<String, dynamic> profile) {
    final name =
        profile['worker_name']?.toString() ??
        (profile['user'] as Map?)?['name']?.toString() ??
        'Team member';
    final role = _label(
      (profile['worker_type'] ?? profile['role'] ?? 'staff').toString(),
    );
    final branch =
        profile['branch_name']?.toString() ??
        (profile['branch'] as Map?)?['name']?.toString() ??
        'All branches';
    final active =
        profile['is_active'] == true || profile['status'] == 'active';
    final editable = _canManage && !_busy;
    return AttendanceEntryCard(
      title: name,
      subtitle: '$role · $branch',
      icon: Icons.badge_outlined,
      leading: AttendanceMemberAvatar(
        member: Map<String, dynamic>.from(profile['user'] as Map? ?? const {}),
        name: name,
      ),
      badge: StatusBadge(label: active ? 'Active' : 'Inactive'),
      onTap: editable ? () => _openProfileSheet(profile) : null,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          AdminMetricStrip(
            metrics: [
              (
                label: 'Monthly salary',
                value: _formatCurrency(
                  profile['monthly_salary'] ?? profile['fixed_salary'],
                ),
              ),
              (label: 'Payout day', value: '${profile['payout_day'] ?? '—'}'),
            ],
          ),
          if (profile['effective_from'] != null)
            Text(
              'Effective ${prettyDate(profile['effective_from'])}${profile['effective_until'] != null ? ' to ${prettyDate(profile['effective_until'])}' : ''}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
      actions: _canManage
          ? Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: editable ? () => _openProfileSheet(profile) : null,
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit salary profile'),
              ),
            )
          : null,
    );
  }

  Widget _commissionCard(Map<String, dynamic> entry) {
    final membership = entry['membership'] as Map?;
    final recipient =
        entry['recipient_name']?.toString() ??
        (entry['recipient'] as Map?)?['name']?.toString() ??
        (entry['user'] as Map?)?['name']?.toString() ??
        'Recipient';
    final member =
        (membership?['member'] as Map?)?['name']?.toString() ??
        entry['member_name']?.toString() ??
        (entry['member'] as Map?)?['name']?.toString() ??
        'Member';
    final plan =
        ((membership?['membership_plan'] ?? membership?['membershipPlan'])
                as Map?)?['name']
            ?.toString() ??
        entry['plan_name']?.toString() ??
        (entry['membership_plan'] as Map?)?['name']?.toString() ??
        membership?['plan_name']?.toString() ??
        'Membership';
    final category =
        ((entry['allocation'] as Map?)?['category'] ??
                entry['category'] ??
                'pt')
            .toString();
    final earnedOn =
        entry['earned_on'] ??
        entry['earned_at'] ??
        entry['created_at'] ??
        entry['date'];
    final theme = Theme.of(context).textTheme;
    return AttendanceEntryCard(
      title: recipient,
      subtitle: [
        category == 'pt' ? 'PT' : _label(category),
        if (earnedOn != null) prettyDate(earnedOn),
      ].join(' · '),
      icon: Icons.trending_up_rounded,
      leading: AttendanceMemberAvatar(
        member: Map<String, dynamic>.from(
          (entry['recipient'] ?? entry['user']) as Map? ?? const {},
        ),
        name: recipient,
      ),
      badge: StatusBadge(
        label: _label(entry['status']?.toString() ?? 'earned'),
      ),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            _formatCurrency(entry['amount'] ?? entry['commission_amount']),
            style: theme.titleMedium,
          ),
          Text(member, style: theme.bodyMedium),
          Text(plan, style: theme.bodySmall),
        ],
      ),
    );
  }
}

class CommissionAllocationsEditor extends StatefulWidget {
  const CommissionAllocationsEditor({
    super.key,
    required this.recipients,
    required this.commissionableExtra,
    required this.allocations,
    required this.onChanged,
  });

  final List<Map<String, dynamic>> recipients;
  final double commissionableExtra;
  final List<Map<String, dynamic>> allocations;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  @override
  State<CommissionAllocationsEditor> createState() =>
      _CommissionAllocationsEditorState();
}

class _CommissionRowDraft {
  _CommissionRowDraft({
    required this.recipientUserId,
    required this.recipientType,
    required this.category,
    required this.calculationType,
    required double value,
    required this.recurrence,
  }) : valueController = TextEditingController(
         text: value > 0
             ? (value == value.roundToDouble()
                   ? value.toInt().toString()
                   : value.toString())
             : '',
       );

  factory _CommissionRowDraft.fromMap(
    Map<String, dynamic> map,
    List<Map<String, dynamic>> recipients,
  ) {
    final uid = _asInt(
      map['recipient_user_id'] ??
          map['user_id'] ??
          (map['recipient'] as Map?)?['id'],
    );
    final recipient = recipients
        .where((r) => _asInt(r['user_id'] ?? r['id']) == uid)
        .firstOrNull;
    final rawType =
        map['recipient_type'] ??
        recipient?['worker_type'] ??
        recipient?['recipient_type'] ??
        recipient?['role'] ??
        'trainer';
    final category = map['category']?.toString() == 'sales' ? 'sales' : 'pt';
    final calcType = map['calculation_type']?.toString() == 'percentage'
        ? 'percentage'
        : 'fixed';
    final recurrence = map['recurrence']?.toString() == 'recurring'
        ? 'recurring'
        : 'one_time';
    return _CommissionRowDraft(
      recipientUserId: uid,
      recipientType: _normalizeWorkerType(rawType),
      category: category,
      calculationType: calcType,
      value: _asDouble(map['value'] ?? map['amount'] ?? map['percentage']),
      recurrence: recurrence,
    );
  }

  int? recipientUserId;
  String recipientType;
  String category;
  String calculationType;
  final TextEditingController valueController;
  String recurrence;

  double get numericValue =>
      double.tryParse(valueController.text.trim()) ?? 0.0;

  double expectedAmount(double commissionableExtra) {
    if (calculationType == 'percentage') {
      return (commissionableExtra * numericValue) / 100.0;
    }
    return numericValue;
  }

  Map<String, dynamic> toPayload() => {
    'recipient_user_id': recipientUserId,
    'recipient_type': recipientType,
    'category': category,
    'calculation_type': calculationType,
    'value': numericValue,
    'recurrence': recurrence,
  };

  void dispose() => valueController.dispose();
}

class _CommissionAllocationsEditorState
    extends State<CommissionAllocationsEditor> {
  late List<_CommissionRowDraft> _rows;

  @override
  void initState() {
    super.initState();
    _rows = widget.allocations
        .map((item) => _CommissionRowDraft.fromMap(item, widget.recipients))
        .toList();
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  void _emit() {
    widget.onChanged(_rows.map((row) => row.toPayload()).toList());
  }

  void _addRow() {
    final firstRecipient = widget.recipients.firstOrNull;
    final defaultUid = _asInt(
      firstRecipient?['user_id'] ?? firstRecipient?['id'],
    );
    final defaultType = _normalizeWorkerType(
      firstRecipient?['worker_type'] ??
          firstRecipient?['recipient_type'] ??
          firstRecipient?['role'] ??
          'trainer',
    );
    setState(() {
      _rows.add(
        _CommissionRowDraft(
          recipientUserId: defaultUid,
          recipientType: defaultType,
          category: 'pt',
          calculationType: 'fixed',
          value: 0,
          recurrence: 'one_time',
        ),
      );
    });
    _emit();
  }

  void _removeRow(int index) {
    final removed = _rows.removeAt(index);
    removed.dispose();
    setState(() {});
    _emit();
  }

  @override
  Widget build(BuildContext context) {
    final allocatedTotal = _rows.fold<double>(
      0.0,
      (sum, row) => sum + row.expectedAmount(widget.commissionableExtra),
    );
    final remaining = widget.commissionableExtra - allocatedTotal;
    final overAllocated = remaining < -0.01;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PremiumCard(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'PT / Commissionable Extra: ${_formatCurrency(widget.commissionableExtra)}',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: _addRow,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add split'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                overAllocated
                    ? 'Over-allocated by ${_formatCurrency(remaining.abs())} (allocated ${_formatCurrency(allocatedTotal)})'
                    : 'Allocated: ${_formatCurrency(allocatedTotal)} · Remaining pool: ${_formatCurrency(max(0.0, remaining))}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: overAllocated
                      ? AppColors.error
                      : AppColors.textSecondary,
                  fontWeight: overAllocated ? FontWeight.w700 : null,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            child: Text(
              'No commission splits added. Tap "Add split" to allocate PT or sales commission.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          )
        else
          ..._rows.asMap().entries.map((entry) {
            final index = entry.key;
            final row = entry.value;
            final validUid =
                widget.recipients.any(
                  (r) =>
                      _asInt(r['user_id'] ?? r['id']) == row.recipientUserId,
                )
                ? row.recipientUserId
                : null;

            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: PremiumCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            initialValue: validUid,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Recipient *',
                              isDense: true,
                            ),
                            items: widget.recipients
                                .map((recipient) {
                                  final uid = _asInt(
                                    recipient['user_id'] ?? recipient['id'],
                                  );
                                  if (uid == null) return null;
                                  final role =
                                      recipient['worker_type'] ??
                                      recipient['recipient_type'] ??
                                      recipient['role'] ??
                                      'trainer';
                                  return DropdownMenuItem<int>(
                                    value: uid,
                                    child: Text(
                                      '${recipient['name'] ?? 'Team member'} ($role)',
                                    ),
                                  );
                                })
                                .whereType<DropdownMenuItem<int>>()
                                .toList(),
                            onChanged: (value) {
                              final recipient = widget.recipients
                                  .where(
                                    (r) =>
                                        _asInt(r['user_id'] ?? r['id']) ==
                                        value,
                                  )
                                  .firstOrNull;
                              setState(() {
                                row.recipientUserId = value;
                                if (recipient != null) {
                                  row.recipientType = _normalizeWorkerType(
                                    recipient['worker_type'] ??
                                        recipient['recipient_type'] ??
                                        recipient['role'],
                                  );
                                }
                              });
                              _emit();
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        IconButton(
                          tooltip: 'Remove split',
                          onPressed: () => _removeRow(index),
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.error,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: row.category,
                            decoration: const InputDecoration(
                              labelText: 'Category',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: 'pt', child: Text('PT')),
                              DropdownMenuItem(
                                value: 'sales',
                                child: Text('Sales'),
                              ),
                            ],
                            onChanged: (value) {
                              setState(() => row.category = value ?? 'pt');
                              _emit();
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: row.calculationType,
                            decoration: const InputDecoration(
                              labelText: 'Calculation',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'percentage',
                                child: Text('Percentage (%)'),
                              ),
                              DropdownMenuItem(
                                value: 'fixed',
                                child: Text('Fixed (Rs)'),
                              ),
                            ],
                            onChanged: (value) {
                              setState(
                                () => row.calculationType = value ?? 'fixed',
                              );
                              _emit();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: row.valueController,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: row.calculationType == 'percentage'
                                  ? 'Share (%)'
                                  : 'Amount (Rs)',
                              isDense: true,
                            ),
                            onChanged: (_) {
                              setState(() {});
                              _emit();
                            },
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: row.recurrence,
                            decoration: const InputDecoration(
                              labelText: 'Recurrence',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'one_time',
                                child: Text('One-time'),
                              ),
                              DropdownMenuItem(
                                value: 'recurring',
                                child: Text('Recurring'),
                              ),
                            ],
                            onChanged: (value) {
                              setState(
                                () => row.recurrence = value ?? 'one_time',
                              );
                              _emit();
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Expected commission: ${_formatCurrency(row.expectedAmount(widget.commissionableExtra))}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

Future<bool> showEditMembershipCommissionsSheet({
  required BuildContext context,
  required AdminRepository repository,
  required Map<String, dynamic> membership,
  int? branchId,
}) async {
  final membershipId = _asInt(membership['id']);
  if (membershipId == null) return false;

  final resolvedBranchId =
      branchId ??
      _asInt(membership['branch_id'] ?? (membership['branch'] as Map?)?['id']);

  final explicitExtra =
      membership['pt_custom_fee'] ??
      membership['commissionable_extra'] ??
      membership['pt_extra_amount'] ??
      membership['pt_extra'] ??
      membership['extra_fee'];
  final double commissionableExtra;
  if (explicitExtra != null) {
    commissionableExtra = max(0.0, _asDouble(explicitExtra));
  } else {
    final finalPrice = _asDouble(
      membership['final_payable_amount'] ??
          membership['final_price'] ??
          membership['agreed_price'] ??
          membership['custom_price'] ??
          membership['total_amount'],
    );
    final basePrice = _asDouble(
      membership['default_plan_price'] ??
          membership['base_price'] ??
          membership['plan_price'] ??
          (membership['membership_plan'] as Map?)?['price'] ??
          (membership['plan'] as Map?)?['price'],
    );
    commissionableExtra = max(0.0, finalPrice - basePrice);
  }

  var allocations =
      ((membership['commission_allocations'] ?? membership['commissions'])
                  as List<dynamic>? ??
              const [])
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .toList();

  List<Map<String, dynamic>> recipients = const [];
  String? loadError;
  var loadingRecipients = true;
  var saving = false;

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) {
      var initiated = false;
      return StatefulBuilder(
        builder: (context, setSheetState) {
          if (!initiated) {
            initiated = true;
            repository
                .fetchCommissionRecipients(branchId: resolvedBranchId)
                .then((loaded) {
                  if (!context.mounted) return;
                  setSheetState(() {
                    recipients = loaded;
                    loadingRecipients = false;
                  });
                })
                .catchError((Object error) {
                  if (!context.mounted) return;
                  setSheetState(() {
                    loadError = userFacingError(error);
                    loadingRecipients = false;
                  });
                });
          }

          return FitModalSurface(
            title: 'Membership Commissions',
            subtitle:
                (membership['membership_plan'] as Map?)?['name']?.toString() ??
                (membership['plan'] as Map?)?['name']?.toString() ??
                membership['plan_name']?.toString() ??
                'Allocate PT & sales commissions',
            icon: Icons.trending_up_rounded,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: loadingRecipients
                  ? const SizedBox(
                      height: 220,
                      child: LoadingState(
                        label: 'Loading eligible commission recipients...',
                      ),
                    )
                  : loadError != null
                  ? ErrorState(
                      message: loadError!,
                      onRetry: () {
                        setSheetState(() {
                          loadingRecipients = true;
                          loadError = null;
                          initiated = false;
                        });
                      },
                    )
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CommissionAllocationsEditor(
                            recipients: recipients,
                            commissionableExtra: commissionableExtra,
                            allocations: allocations,
                            onChanged: (updated) => allocations = updated,
                          ),
                          const SizedBox(height: AppSpacing.lg),
                          GradientButton(
                            label: saving
                                ? 'Saving...'
                                : 'Save Commission Splits',
                            icon: Icons.check_rounded,
                            loading: saving,
                            expanded: true,
                            onPressed: saving
                                ? null
                                : () async {
                                    double totalExpected = 0;
                                    for (final row in allocations) {
                                      if (row['recipient_user_id'] == null) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Choose a recipient for every split row.',
                                            ),
                                          ),
                                        );
                                        return;
                                      }
                                      final val = _asDouble(row['value']);
                                      if (val <= 0) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          const SnackBar(
                                            content: Text(
                                              'Enter a positive commission value for every split row.',
                                            ),
                                          ),
                                        );
                                        return;
                                      }
                                      totalExpected +=
                                          row['calculation_type'] ==
                                              'percentage'
                                          ? (commissionableExtra * val) / 100.0
                                          : val;
                                    }

                                    if (totalExpected >
                                        commissionableExtra + 0.01) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Combined commission (${_formatCurrency(totalExpected)}) cannot exceed commissionable extra (${_formatCurrency(commissionableExtra)}).',
                                          ),
                                        ),
                                      );
                                      return;
                                    }

                                    setSheetState(() => saving = true);
                                    try {
                                      await repository
                                          .updateMembershipCommissions(
                                            membershipId,
                                            allocations,
                                          );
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
          );
        },
      );
    },
  );

  return result == true;
}
