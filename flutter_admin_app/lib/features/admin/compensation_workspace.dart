import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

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
  late String _month;
  int? _branchId;
  int _tab = 0;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _data = const {};

  @override
  void initState() {
    super.initState();
    _month = DateFormat('yyyy-MM').format(DateTime.now());
    _branchId = widget.repository.activeBranchId;
    _load();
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await widget.repository.fetchCompensation(
        month: _month,
        branchId: _branchId,
      );
      if (!mounted) return;
      setState(() => _data = data);
    } catch (error) {
      if (mounted) setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _shiftMonth(int deltaMonths) {
    final parts = _month.split('-');
    final year = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
    final month = parts.length > 1 ? int.tryParse(parts[1]) : null;
    final current = DateTime(
      year ?? DateTime.now().year,
      (month ?? DateTime.now().month) + deltaMonths,
      1,
    );
    setState(() => _month = DateFormat('yyyy-MM').format(current));
    _load();
  }

  Future<void> _pickMonth() async {
    final parts = _month.split('-');
    final initial = DateTime(
      int.tryParse(parts.firstOrNull ?? '') ?? DateTime.now().year,
      int.tryParse(parts.length > 1 ? parts[1] : '') ?? DateTime.now().month,
      1,
    );
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now().add(const Duration(days: 730)),
      helpText: 'Select payroll month',
    );
    if (picked == null || !mounted) return;
    setState(() => _month = DateFormat('yyyy-MM').format(picked));
    _load();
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
    await _runMutation(
      () => widget.repository.generatePayrollStatements(_month),
      'Payroll statements generated for $_month.',
    );
  }

  Future<void> _openStatementDetail(Map<String, dynamic> statement) async {
    final id = _asInt(statement['id']);
    if (id == null) return;
    try {
      final detail = await widget.repository.fetchPayrollStatementDetail(id);
      if (!mounted) return;
      final stmt = Map<String, dynamic>.from(
        detail['statement'] as Map? ?? detail,
      );
      final payments =
          ((detail['payments'] ?? stmt['payments']) as List<dynamic>? ??
                  const [])
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList();
      final earnings =
          ((detail['earnings'] ?? stmt['earnings']) as List<dynamic>? ??
                  const [])
              .whereType<Map>()
              .map(Map<String, dynamic>.from)
              .toList();

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => FitModalSurface(
          title:
              stmt['worker_name']?.toString() ??
              (stmt['user'] as Map?)?['name']?.toString() ??
              statement['worker_name']?.toString() ??
              'Statement breakdown',
          subtitle: 'Month $_month · Payroll & commission breakdown',
          icon: Icons.receipt_long_rounded,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PremiumCard(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Wrap(
                      spacing: AppSpacing.lg,
                      runSpacing: AppSpacing.sm,
                      children: [
                        _metricInline(
                          sheetContext,
                          'Fixed salary',
                          _formatCurrency(
                            stmt['salary_amount'] ??
                                stmt['fixed_salary'] ??
                                stmt['base_salary'] ??
                                statement['salary_amount'] ??
                                statement['fixed_salary'] ??
                                statement['base_salary'],
                          ),
                        ),
                        _metricInline(
                          sheetContext,
                          'Commission',
                          _formatCurrency(
                            stmt['commission_amount'] ??
                                stmt['earned_commission'] ??
                                statement['commission_amount'],
                          ),
                        ),
                        _metricInline(
                          sheetContext,
                          'Net payable',
                          _formatCurrency(
                            stmt['net_payable_amount'] ??
                                stmt['net_payable'] ??
                                stmt['total_payable'] ??
                                statement['net_payable_amount'] ??
                                statement['net_payable'] ??
                                statement['total_payable'],
                          ),
                        ),
                        _metricInline(
                          sheetContext,
                          'Paid',
                          _formatCurrency(
                            stmt['paid_amount'] ??
                                stmt['paid'] ??
                                statement['paid_amount'],
                          ),
                        ),
                        _metricInline(
                          sheetContext,
                          'Balance',
                          _formatCurrency(
                            stmt['remaining_amount'] ??
                                stmt['balance_due'] ??
                                stmt['balance'] ??
                                statement['remaining_amount'],
                          ),
                        ),
                      ],
                    ),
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
                          (membershipMap?['member'] as Map?)?['name']
                              ?.toString() ??
                          earning['member_name']?.toString() ??
                          (earning['member'] as Map?)?['name']?.toString();
                      final planName =
                          ((membershipMap?['membership_plan'] ??
                                      membershipMap?['membershipPlan'])
                                  as Map?)?['name']
                              ?.toString() ??
                          earning['plan_name']?.toString() ??
                          (earning['membership_plan'] as Map?)?['name']
                              ?.toString() ??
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
                                      style: Theme.of(
                                        sheetContext,
                                      ).textTheme.titleSmall,
                                    ),
                                    Text(
                                      [
                                        if (planName != null &&
                                            planName.trim().isNotEmpty)
                                          planName.trim(),
                                        category.toUpperCase(),
                                        prettyDate(
                                          earning['earned_at'] ??
                                              earning['created_at'],
                                        ),
                                      ].join(' · '),
                                      style: Theme.of(
                                        sheetContext,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _formatCurrency(
                                  earning['amount'] ??
                                      earning['commission_amount'],
                                ),
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .titleSmall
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
                                      (payment['payment_mode']?.toString() ??
                                              'cash')
                                          .toUpperCase(),
                                      style: Theme.of(
                                        sheetContext,
                                      ).textTheme.titleSmall,
                                    ),
                                    Text(
                                      [
                                        prettyDate(
                                          payment['paid_at'] ??
                                              payment['created_at'],
                                        ),
                                        if ((payment['reference']?.toString() ??
                                                '')
                                            .trim()
                                            .isNotEmpty)
                                          'Ref: ${payment['reference']}',
                                        if ((payment['notes']?.toString() ?? '')
                                            .trim()
                                            .isNotEmpty)
                                          payment['notes'].toString(),
                                      ].join(' · '),
                                      style: Theme.of(
                                        sheetContext,
                                      ).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                _formatCurrency(payment['amount']),
                                style: Theme.of(sheetContext)
                                    .textTheme
                                    .titleSmall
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
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    }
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
      text: DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    final notesController = TextEditingController();
    var paymentMode = 'upi';
    var saving = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          amountController,
          referenceController,
          paidAtController,
          notesController,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) => FitModalSurface(
            title: 'Record Payout',
            subtitle:
                '${statement['worker_name'] ?? (statement['user'] as Map?)?['name'] ?? 'Team member'} · Remaining ${_formatCurrency(remaining)}',
            icon: Icons.payments_rounded,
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
                          if (parsed == null || parsed <= 0) {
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
                            context: context,
                            initialDate:
                                DateTime.tryParse(paidAtController.text) ??
                                DateTime.now(),
                            firstDate: DateTime(2020, 1, 1),
                            lastDate: DateTime.now().add(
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
                        decoration: InputDecoration(
                          labelText: 'Paid at (YYYY-MM-DD) *',
                          suffixIcon: IconButton(
                            icon: const Icon(Icons.calendar_today_rounded),
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate:
                                    DateTime.tryParse(paidAtController.text) ??
                                    DateTime.now(),
                                firstDate: DateTime(2020, 1, 1),
                                lastDate: DateTime.now().add(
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
                      const SizedBox(height: AppSpacing.sm),
                      TextFormField(
                        controller: notesController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Notes (optional)',
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      GradientButton(
                        label: saving ? 'Recording...' : 'Record Payout',
                        icon: Icons.check_circle_outline_rounded,
                        loading: saving,
                        expanded: true,
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setSheetState(() => saving = true);
                                try {
                                  await widget.repository.payPayrollStatement(
                                    id,
                                    {
                                      'amount': double.parse(
                                        amountController.text.trim(),
                                      ),
                                      'payment_mode': paymentMode,
                                      if (referenceController.text
                                          .trim()
                                          .isNotEmpty)
                                        'reference': referenceController.text
                                            .trim(),
                                      'paid_at': paidAtController.text.trim(),
                                      if (notesController.text
                                          .trim()
                                          .isNotEmpty)
                                        'notes': notesController.text.trim(),
                                    },
                                  );
                                  if (context.mounted) {
                                    Navigator.of(context).pop(true);
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(userFacingError(error)),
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
    int? branchId =
        _asInt(
          existing?['branch_id'] ?? (existing?['branch'] as Map?)?['id'],
        ) ??
        _branchId;
    final salaryController = TextEditingController(
      text: existing != null
          ? _asDouble(
              existing['monthly_salary'] ?? existing['fixed_salary'],
            ).toStringAsFixed(0)
          : '',
    );
    final payoutDayController = TextEditingController(
      text: (_asInt(existing?['payout_day']) ?? 5).toString(),
    );
    final effectiveFromController = TextEditingController(
      text:
          existing?['effective_from']?.toString().split('T').first ??
          DateFormat('yyyy-MM-dd').format(DateTime.now()),
    );
    final effectiveUntilController = TextEditingController(
      text: existing?['effective_until']?.toString().split('T').first ?? '',
    );
    var isActive = existing == null
        ? true
        : (existing['is_active'] == true || existing['status'] == 'active');
    var saving = false;

    final branches = _branches;
    if (branchId != null && !branches.any((b) => _asInt(b['id']) == branchId)) {
      branchId = null;
    }

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          salaryController,
          payoutDayController,
          effectiveFromController,
          effectiveUntilController,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) => FitModalSurface(
            title: existing == null
                ? 'Add Salary Profile'
                : 'Update Salary Profile',
            subtitle:
                'Configure monthly fixed salary, payout day, and active window.',
            icon: Icons.badge_rounded,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.80,
              ),
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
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
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: workerType,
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
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              initialValue: branchId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Branch',
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('All branches'),
                                ),
                                ...branches.map(
                                  (b) => DropdownMenuItem<int?>(
                                    value: _asInt(b['id']),
                                    child: Text(
                                      b['name']?.toString() ?? 'Branch',
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (value) =>
                                  setSheetState(() => branchId = value),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: salaryController,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Monthly salary (Rs) *',
                              ),
                              validator: (value) {
                                final parsed = double.tryParse(
                                  value?.trim() ?? '',
                                );
                                if (parsed == null || parsed < 0) {
                                  return 'Enter valid salary';
                                }
                                return null;
                              },
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: TextFormField(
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
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          Future<void> pickEffectiveFrom() async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate:
                                  DateTime.tryParse(
                                    effectiveFromController.text,
                                  ) ??
                                  DateTime.now(),
                              firstDate: DateTime(2020, 1, 1),
                              lastDate: DateTime.now().add(
                                const Duration(days: 730),
                              ),
                            );
                            if (picked != null) {
                              setSheetState(() {
                                effectiveFromController.text = DateFormat(
                                  'yyyy-MM-dd',
                                ).format(picked);
                              });
                            }
                          }

                          Future<void> pickEffectiveUntil() async {
                            final fromDate = DateTime.tryParse(
                              effectiveFromController.text.trim(),
                            );
                            final initialRaw =
                                DateTime.tryParse(
                                  effectiveUntilController.text,
                                ) ??
                                fromDate ??
                                DateTime.now();
                            final firstDate = fromDate ?? DateTime(2020, 1, 1);
                            final initialDate = initialRaw.isBefore(firstDate)
                                ? firstDate
                                : initialRaw;
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: initialDate,
                              firstDate: firstDate,
                              lastDate: DateTime.now().add(
                                const Duration(days: 1825),
                              ),
                            );
                            if (picked != null) {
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
                              if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(
                                text,
                              )) {
                                return 'Use YYYY-MM-DD';
                              }
                              final untilDate = DateTime.tryParse(text);
                              final fromDate = DateTime.tryParse(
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

                          if (constraints.maxWidth < 420) {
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
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active salary profile'),
                        subtitle: const Text(
                          'Included when generating monthly payroll statements.',
                        ),
                        value: isActive,
                        onChanged: (value) =>
                            setSheetState(() => isActive = value),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      GradientButton(
                        label: saving ? 'Saving...' : 'Save Salary Profile',
                        icon: Icons.save_rounded,
                        loading: saving,
                        expanded: true,
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate()) return;
                                setSheetState(() => saving = true);
                                try {
                                  await widget.repository
                                      .saveCompensationProfile({
                                        if (existing?['id'] != null)
                                          'id': existing!['id'],
                                        'user_id': selectedUserId,
                                        'worker_type': workerType,
                                        'branch_id': branchId,
                                        'monthly_salary': double.parse(
                                          salaryController.text.trim(),
                                        ),
                                        'payout_day': int.parse(
                                          payoutDayController.text.trim(),
                                        ),
                                        'effective_from':
                                            effectiveFromController.text.trim(),
                                        'effective_until':
                                            effectiveUntilController.text
                                                .trim()
                                                .isEmpty
                                            ? null
                                            : effectiveUntilController.text
                                                  .trim(),
                                        'is_active': isActive,
                                      });
                                  if (context.mounted) {
                                    Navigator.of(context).pop(true);
                                  }
                                } catch (error) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(userFacingError(error)),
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

  Widget _metricInline(BuildContext context, String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final branches = _branches;
    final activeBranchValid =
        _branchId == null ||
        branches.any((b) => _asInt(b['id']) == _branchId);
    final selectedBranch = activeBranchValid ? _branchId : null;

    return AsyncStateView(
      isLoading: _loading,
      error: _error,
      onRetry: _load,
      loadingChild: const LoadingState(
        label: 'Loading payroll, salary profiles, and commissions...',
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
                              'Payroll & Commissions',
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Manage trainer/staff fixed salaries, PT & sales commissions, and monthly payouts.',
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
                  const SizedBox(height: AppSpacing.md),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSoft,
                          borderRadius: BorderRadius.circular(
                            AppSpacing.radiusSm,
                          ),
                          border: Border.all(color: AppColors.stroke),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Previous month',
                              onPressed: _busy ? null : () => _shiftMonth(-1),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            InkWell(
                              onTap: _busy ? null : _pickMonth,
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.xs,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.calendar_month_rounded,
                                      size: 18,
                                      color: AppColors.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      _month,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Next month',
                              onPressed: _busy ? null : () => _shiftMonth(1),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<int?>(
                          initialValue: selectedBranch,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Branch',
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
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            _buildKpiGrid(),
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                ChoiceChip(
                  label: Text('Statements (${_statements.length})'),
                  selected: _tab == 0,
                  onSelected: (_) => setState(() => _tab = 0),
                ),
                ChoiceChip(
                  label: Text('Salary Profiles (${_profiles.length})'),
                  selected: _tab == 1,
                  onSelected: (_) => setState(() => _tab = 1),
                ),
                ChoiceChip(
                  label: Text('Commission Audit (${_earnings.length})'),
                  selected: _tab == 2,
                  onSelected: (_) => setState(() => _tab = 2),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (_tab == 0) ..._buildStatementsTab(context),
            if (_tab == 1) ..._buildProfilesTab(context),
            if (_tab == 2) ..._buildAuditTab(context),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiGrid() {
    final activeProfilesCount =
        _asInt(
          _summary['active_profiles'] ?? _summary['active_profiles_count'],
        ) ??
        _profiles.where((p) => p['is_active'] == true).length;
    final salaryCommitment = _formatCurrency(
      _summary['salary_commitment'] ?? _summary['fixed_salary_total'],
    );
    final earnedCommission = _formatCurrency(
      _summary['earned_commission'] ?? _summary['commission_total'],
    );
    final netPayable = _formatCurrency(
      _summary['net_payable'] ?? _summary['total_payable'],
    );
    final paid = _formatCurrency(
      _summary['paid'] ?? _summary['paid_total'] ?? _summary['total_paid'],
    );
    final remaining = _formatCurrency(
      _summary['remaining'] ??
          _summary['balance_due'] ??
          _summary['remaining_total'],
    );

    final cards = <Widget>[
      StatCard(
        label: 'Active Profiles',
        value: '$activeProfilesCount',
        icon: Icons.badge_rounded,
        color: AppColors.primary,
      ),
      StatCard(
        label: 'Salary Commitment',
        value: salaryCommitment,
        icon: Icons.account_balance_wallet_rounded,
        color: AppColors.info,
      ),
      StatCard(
        label: 'Earned Commission',
        value: earnedCommission,
        icon: Icons.trending_up_rounded,
        color: AppColors.accentPurple,
      ),
      StatCard(
        label: 'Net Payable',
        value: netPayable,
        icon: Icons.receipt_long_rounded,
        color: AppColors.primaryBright,
      ),
      StatCard(
        label: 'Paid',
        value: paid,
        icon: Icons.check_circle_rounded,
        color: AppColors.success,
      ),
      StatCard(
        label: 'Remaining',
        value: remaining,
        icon: Icons.pending_actions_rounded,
        color: AppColors.warning,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 960
            ? 3
            : constraints.maxWidth >= 560
            ? 2
            : 1;
        final itemWidth =
            (constraints.maxWidth - (columns - 1) * AppSpacing.sm) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: cards
              .map((card) => SizedBox(width: itemWidth, child: card))
              .toList(),
        );
      },
    );
  }

  List<Widget> _buildStatementsTab(BuildContext context) {
    final statements = _statements;
    return [
      PremiumCard(
        child: LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth >= 520 && _canManage
                      ? constraints.maxWidth - 200
                      : constraints.maxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Monthly Statements · $_month',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Compile active salary profiles and earned commissions into payable statements.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_canManage)
                GradientButton(
                  label: 'Generate Month',
                  icon: Icons.bolt_rounded,
                  loading: _busy,
                  onPressed: _busy ? null : _generateMonth,
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      if (statements.isEmpty)
        EmptyState(
          title: 'No statements for $_month',
          message:
              'Generate monthly statements to calculate fixed salaries and earned commissions.',
          icon: Icons.receipt_long_rounded,
          action: _canManage
              ? GradientButton(
                  label: 'Generate Month',
                  icon: Icons.play_arrow_rounded,
                  onPressed: _busy ? null : _generateMonth,
                )
              : null,
        )
      else
        ...statements.map((stmt) {
          final workerName =
              stmt['worker_name']?.toString() ??
              (stmt['user'] as Map?)?['name']?.toString() ??
              'Team member';
          final role = _resolveStatementWorkerType(stmt);
          final fixedSalary = _asDouble(
            stmt['salary_amount'] ??
                stmt['fixed_salary'] ??
                stmt['base_salary'],
          );
          final commission = _asDouble(
            stmt['commission_amount'] ??
                stmt['earned_commission'] ??
                stmt['commission'],
          );
          final netPayable = _asDouble(
            stmt['net_payable_amount'] ??
                stmt['net_payable'] ??
                stmt['total_payable'],
          );
          final paid = _asDouble(stmt['paid_amount'] ?? stmt['paid']);
          final balance = _asDouble(
            stmt['remaining_amount'] ??
                stmt['balance_due'] ??
                stmt['balance'] ??
                max(0.0, netPayable - paid),
          );
          final status = stmt['status']?.toString() ?? 'pending';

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
                              workerName,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              role.toUpperCase(),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      StatusBadge(label: status),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.lg,
                    runSpacing: AppSpacing.xs,
                    children: [
                      _metricInline(
                        context,
                        'Fixed',
                        _formatCurrency(fixedSalary),
                      ),
                      _metricInline(
                        context,
                        'Commission',
                        _formatCurrency(commission),
                      ),
                      _metricInline(
                        context,
                        'Net Payable',
                        _formatCurrency(netPayable),
                      ),
                      _metricInline(context, 'Paid', _formatCurrency(paid)),
                      _metricInline(
                        context,
                        'Balance',
                        _formatCurrency(balance),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openStatementDetail(stmt),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('Details'),
                      ),
                      if (balance > 0.009 && _canManage)
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _openPayoutSheet(stmt),
                          icon: const Icon(Icons.payments_rounded, size: 18),
                          label: const Text('Record Payout'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
    ];
  }

  List<Widget> _buildProfilesTab(BuildContext context) {
    final profiles = _profiles;
    return [
      PremiumCard(
        child: LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth >= 560 && _canManage
                      ? constraints.maxWidth - 280
                      : constraints.maxWidth,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Salary Profiles',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Configure recurring monthly salaries and scheduled payout days.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_canManage)
                GradientButton(
                  label: 'Add / Update Salary Profile',
                  icon: Icons.add_rounded,
                  onPressed: _busy ? null : () => _openProfileSheet(),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      if (profiles.isEmpty)
        EmptyState(
          title: 'No salary profiles configured',
          message:
              'Add fixed salary profiles for trainers and staff to automate monthly payroll.',
          icon: Icons.badge_rounded,
          action: _canManage
              ? GradientButton(
                  label: 'Add Salary Profile',
                  icon: Icons.add_rounded,
                  onPressed: () => _openProfileSheet(),
                )
              : null,
        )
      else
        ...profiles.map((profile) {
          final name =
              profile['worker_name']?.toString() ??
              (profile['user'] as Map?)?['name']?.toString() ??
              'Team member';
          final workerType =
              (profile['worker_type'] ?? profile['role'] ?? 'staff').toString();
          final branchName =
              profile['branch_name']?.toString() ??
              (profile['branch'] as Map?)?['name']?.toString() ??
              'All branches';
          final isActive =
              profile['is_active'] == true || profile['status'] == 'active';
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: PremiumCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            StatusBadge(
                              label: isActive ? 'Active' : 'Inactive',
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            workerType.toUpperCase(),
                            branchName,
                            '${_formatCurrency(profile['monthly_salary'] ?? profile['fixed_salary'])} / mo',
                            'Payout day ${profile['payout_day'] ?? '--'}',
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Effective ${prettyDate(profile['effective_from'])}${profile['effective_until'] != null ? ' to ${prettyDate(profile['effective_until'])}' : ''}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (_canManage)
                    IconButton(
                      tooltip: 'Edit salary profile',
                      onPressed: _busy
                          ? null
                          : () => _openProfileSheet(profile),
                      icon: const Icon(Icons.edit_outlined),
                    ),
                ],
              ),
            ),
          );
        }),
    ];
  }

  List<Widget> _buildAuditTab(BuildContext context) {
    final earnings = _earnings;
    if (earnings.isEmpty) {
      return const [
        EmptyState(
          title: 'No commission entries for this period',
          message:
              'PT and sales commissions allocated on memberships will appear here.',
          icon: Icons.trending_up_rounded,
        ),
      ];
    }
    return earnings.map((entry) {
      final membershipMap = entry['membership'] as Map?;
      final recipient =
          entry['recipient_name']?.toString() ??
          (entry['recipient'] as Map?)?['name']?.toString() ??
          (entry['user'] as Map?)?['name']?.toString() ??
          'Recipient';
      final memberName =
          (membershipMap?['member'] as Map?)?['name']?.toString() ??
          entry['member_name']?.toString() ??
          (entry['member'] as Map?)?['name']?.toString() ??
          'Member';
      final planName =
          ((membershipMap?['membership_plan'] ??
                      membershipMap?['membershipPlan'])
                  as Map?)?['name']
              ?.toString() ??
          entry['plan_name']?.toString() ??
          (entry['membership_plan'] as Map?)?['name']?.toString() ??
          membershipMap?['plan_name']?.toString() ??
          'Membership';
      final category =
          ((entry['allocation'] as Map?)?['category'] ??
                  entry['category'] ??
                  'pt')
              .toString()
              .toUpperCase();
      final status = entry['status']?.toString() ?? 'earned';
      final amount = _formatCurrency(
        entry['amount'] ?? entry['commission_amount'],
      );
      final date = prettyDate(
        entry['earned_at'] ?? entry['created_at'] ?? entry['date'],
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
                    Text(
                      recipient,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$memberName · $planName',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$category · $date',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    amount,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  StatusBadge(label: status),
                ],
              ),
            ],
          ),
        ),
      );
    }).toList();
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
