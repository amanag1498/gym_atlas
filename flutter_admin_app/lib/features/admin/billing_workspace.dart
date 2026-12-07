import 'package:gym_flutter_core/india_time.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

Map<String, dynamic> _billMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _billInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

double _billDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

String? _billText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

bool _isBillingPermissionDenied(Object? error) {
  final text = error?.toString().toLowerCase() ?? '';
  return text.contains('403') ||
      text.contains('forbidden') ||
      text.contains('unauthorized');
}

String _billTitleCase(String value) {
  final cleaned = value.trim().replaceAll('_', ' ');
  if (cleaned.isEmpty) return '';
  return cleaned
      .split(RegExp(r'\s+'))
      .map(
        (w) => w.isEmpty
            ? ''
            : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
      )
      .join(' ');
}

String _formatBillCurrency(Object? raw) {
  final value = _billDouble(raw);
  return NumberFormat.currency(
    locale: 'en_IN',
    symbol: 'Rs ',
    decimalDigits: value == value.truncateToDouble() ? 0 : 2,
  ).format(value);
}

String _formatBillDate(Object? raw) {
  final text = _billText(raw);
  if (text == null) return '--';
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM yyyy').format(inIndia(parsed));
}

String _formatBillDateTime(Object? raw) {
  final text = _billText(raw);
  if (text == null) return '--';
  final parsed = tryParseIndiaDate(text);
  if (parsed == null) return text;
  return DateFormat('dd MMM, hh:mm a').format(inIndia(parsed));
}

int? _membershipMemberId(Map<String, dynamic> membership) =>
    _billInt(membership['member_id']) ??
    _billInt(_billMap(membership['member'])['id']);

enum BillingWorkspaceTab { payments, dues, ledger }

enum _PaymentFilterStatus { all, paid, reversed }

enum _DueFilterStatus { all, pending, overdue, partial }

enum _PaymentCardAction { invoice, history, reverse }

enum _DueCardAction { collect, history }

class GymBillingWorkspace extends StatefulWidget {
  const GymBillingWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
    required this.canCollectPayment,
    required this.onOpenMemberDetail,
    this.initialTab = BillingWorkspaceTab.payments,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final bool canCollectPayment;
  final BillingWorkspaceTab initialTab;
  final Future<void> Function(Map<String, dynamic>) onOpenMemberDetail;

  @override
  State<GymBillingWorkspace> createState() => _GymBillingWorkspaceState();
}

class _GymBillingWorkspaceState extends State<GymBillingWorkspace> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  late BillingWorkspaceTab _selectedTab = widget.initialTab;
  final List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];

  bool _loading = true;
  bool _actionBusy = false;
  bool _ledgerExportBusy = false;
  String? _error;

  int _page = 1;
  int _lastPage = 1;

  // Filters
  _PaymentFilterStatus _paymentStatusFilter = _PaymentFilterStatus.all;
  String _paymentModeFilter = '';
  _DueFilterStatus _dueStatusFilter = _DueFilterStatus.all;
  String _ledgerDirectionFilter = '';
  String _ledgerEntryTypeFilter = '';

  double _pendingDuesTotal = 0;
  double _overdueDuesTotal = 0;
  int _dueMemberCount = 0;
  bool _summaryLoaded = false;
  Map<String, dynamic> _ledgerSummary = const {};

  bool get _hasMore => _page < _lastPage;

  int get _activeFilterCount => switch (_selectedTab) {
    BillingWorkspaceTab.payments =>
      (_paymentStatusFilter != _PaymentFilterStatus.all ? 1 : 0) +
          (_paymentModeFilter.isNotEmpty ? 1 : 0),
    BillingWorkspaceTab.dues =>
      _dueStatusFilter != _DueFilterStatus.all ? 1 : 0,
    BillingWorkspaceTab.ledger =>
      (_ledgerDirectionFilter.isNotEmpty ? 1 : 0) +
          (_ledgerEntryTypeFilter.isNotEmpty ? 1 : 0),
  };

  @override
  void initState() {
    super.initState();
    _loadDueSummary();
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadDueSummary() async {
    try {
      final results = await Future.wait<Object?>([
        widget.repository.fetchGymPaymentReports(),
        widget.repository.fetchGymDues(page: 1, perPage: 1),
      ]);
      if (!mounted) return;
      final reports = _billMap(results[0]);
      final duesResp = results[1] as PaginatedResponse<Map<String, dynamic>>;
      setState(() {
        _pendingDuesTotal = _billDouble(reports['pending_dues']);
        _overdueDuesTotal = _billDouble(reports['overdue_dues']);
        _dueMemberCount = duesResp.total;
        _summaryLoaded = true;
      });
    } catch (_) {
      // Keep cached values if report fails cleanly.
    }
  }

  Map<String, dynamic>? _queryParameters() {
    final params = <String, dynamic>{};
    final search = _searchController.text.trim();

    if (_selectedTab == BillingWorkspaceTab.ledger) {
      if (search.isNotEmpty) {
        params['search'] = search;
        params['ledger_search'] = search;
      }
      if (_ledgerDirectionFilter.isNotEmpty) {
        params['direction'] = _ledgerDirectionFilter;
        params['ledger_direction'] = _ledgerDirectionFilter;
      }
      if (_ledgerEntryTypeFilter.isNotEmpty) {
        params['entry_type'] = _ledgerEntryTypeFilter;
        params['ledger_entry_type'] = _ledgerEntryTypeFilter;
      }
      return params.isEmpty ? null : params;
    }

    if (search.isNotEmpty) {
      params['member_search'] = search;
      params['search'] = search;
    }

    if (_selectedTab == BillingWorkspaceTab.payments) {
      if (_paymentModeFilter.isNotEmpty) {
        params['payment_mode'] = _paymentModeFilter;
      }
      switch (_paymentStatusFilter) {
        case _PaymentFilterStatus.all:
          break;
        case _PaymentFilterStatus.paid:
          params['payment_status'] = 'paid';
        case _PaymentFilterStatus.reversed:
          params['status'] = 'reversed';
      }
    } else if (_selectedTab == BillingWorkspaceTab.dues) {
      switch (_dueStatusFilter) {
        case _DueFilterStatus.all:
          break;
        case _DueFilterStatus.pending:
          params['exclude_overdue'] = 1;
        case _DueFilterStatus.overdue:
          params['overdue_only'] = true;
          params['payment_status'] = 'overdue';
        case _DueFilterStatus.partial:
          params['payment_status'] = 'partial';
      }
    }

    return params.isEmpty ? null : params;
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _loadDueSummary();
    }
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _lastPage = 1;
        _items.clear();
      }
    });

    try {
      PaginatedResponse<Map<String, dynamic>> response;
      if (_selectedTab == BillingWorkspaceTab.ledger) {
        final result = await widget.repository.fetchGymLedgerEntriesWithMeta(
          page: _page,
          perPage: 20,
          queryParameters: _queryParameters(),
        );
        response = result['page'] as PaginatedResponse<Map<String, dynamic>>;
        _ledgerSummary = _billMap(result['summary']);
      } else if (_selectedTab == BillingWorkspaceTab.payments) {
        response = await widget.repository.fetchGymPayments(
          page: _page,
          perPage: 15,
          queryParameters: _queryParameters(),
        );
      } else {
        response = await widget.repository.fetchGymDues(
          page: _page,
          perPage: 15,
          queryParameters: _queryParameters(),
        );
      }

      if (!mounted) return;
      setState(() {
        if (_page == 1) {
          _items
            ..clear()
            ..addAll(response.items);
        } else {
          _items.addAll(response.items);
        }
        _page = response.currentPage;
        _lastPage = response.lastPage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = userFacingError(error));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _onSearchChanged(String _) {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load(reset: true);
    });
  }

  void _resetFilters() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      switch (_selectedTab) {
        case BillingWorkspaceTab.payments:
          _paymentStatusFilter = _PaymentFilterStatus.all;
          _paymentModeFilter = '';
        case BillingWorkspaceTab.dues:
          _dueStatusFilter = _DueFilterStatus.all;
        case BillingWorkspaceTab.ledger:
          _ledgerDirectionFilter = '';
          _ledgerEntryTypeFilter = '';
      }
    });
    _load(reset: true);
  }

  Future<void> _openFilterSheet() async {
    var payStatusDraft = _paymentStatusFilter;
    var payModeDraft = _paymentModeFilter;
    var dueStatusDraft = _dueStatusFilter;
    var ledgerDirDraft = _ledgerDirectionFilter;
    var ledgerTypeDraft = _ledgerEntryTypeFilter;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceSoft,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) {
          final theme = Theme.of(context).textTheme;
          return SafeArea(
            top: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.viewInsetsOf(context).bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            switch (_selectedTab) {
                              BillingWorkspaceTab.payments => 'Payment filters',
                              BillingWorkspaceTab.dues => 'Due filters',
                              BillingWorkspaceTab.ledger => 'Ledger filters',
                            },
                            style: theme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const AdminSheetCloseButton(),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_selectedTab == BillingWorkspaceTab.payments) ...[
                      Text('Status', style: theme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _BillingChoicePill(
                            label: 'All payments',
                            selected:
                                payStatusDraft == _PaymentFilterStatus.all,
                            onTap: () => updateSheet(
                              () => payStatusDraft = _PaymentFilterStatus.all,
                            ),
                          ),
                          _BillingChoicePill(
                            label: 'Paid',
                            selected:
                                payStatusDraft == _PaymentFilterStatus.paid,
                            onTap: () => updateSheet(
                              () => payStatusDraft = _PaymentFilterStatus.paid,
                            ),
                          ),
                          _BillingChoicePill(
                            label: 'Reversed',
                            selected:
                                payStatusDraft == _PaymentFilterStatus.reversed,
                            onTap: () => updateSheet(
                              () => payStatusDraft =
                                  _PaymentFilterStatus.reversed,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text('Payment mode', style: theme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final mode in const [
                            ('', 'All modes'),
                            ('cash', 'Cash'),
                            ('upi', 'UPI'),
                            ('card', 'Card'),
                            ('bank', 'Bank'),
                          ])
                            _BillingChoicePill(
                              label: mode.$2,
                              selected: payModeDraft == mode.$1,
                              onTap: () =>
                                  updateSheet(() => payModeDraft = mode.$1),
                            ),
                        ],
                      ),
                    ] else if (_selectedTab == BillingWorkspaceTab.dues) ...[
                      Text('Due bucket', style: theme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _BillingChoicePill(
                            label: 'All dues',
                            selected: dueStatusDraft == _DueFilterStatus.all,
                            onTap: () => updateSheet(
                              () => dueStatusDraft = _DueFilterStatus.all,
                            ),
                          ),
                          _BillingChoicePill(
                            label: 'Pending',
                            selected:
                                dueStatusDraft == _DueFilterStatus.pending,
                            onTap: () => updateSheet(
                              () => dueStatusDraft = _DueFilterStatus.pending,
                            ),
                          ),
                          _BillingChoicePill(
                            label: 'Overdue',
                            selected:
                                dueStatusDraft == _DueFilterStatus.overdue,
                            onTap: () => updateSheet(
                              () => dueStatusDraft = _DueFilterStatus.overdue,
                            ),
                          ),
                          _BillingChoicePill(
                            label: 'Partial payments',
                            selected:
                                dueStatusDraft == _DueFilterStatus.partial,
                            onTap: () => updateSheet(
                              () => dueStatusDraft = _DueFilterStatus.partial,
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      Text('Direction', style: theme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _BillingChoicePill(
                            label: 'All',
                            selected: ledgerDirDraft.isEmpty,
                            onTap: () => updateSheet(() => ledgerDirDraft = ''),
                          ),
                          _BillingChoicePill(
                            label: 'Inflow',
                            selected: ledgerDirDraft == 'inflow',
                            onTap: () =>
                                updateSheet(() => ledgerDirDraft = 'inflow'),
                          ),
                          _BillingChoicePill(
                            label: 'Outflow',
                            selected: ledgerDirDraft == 'outflow',
                            onTap: () =>
                                updateSheet(() => ledgerDirDraft = 'outflow'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text('Entry type', style: theme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in const [
                            ('', 'All types'),
                            ('membership_collection', 'Membership collection'),
                            ('payroll', 'Payroll'),
                            ('expense', 'Expense'),
                            ('other_income', 'Other income'),
                            ('refund', 'Refund'),
                            ('adjustment', 'Adjustment'),
                          ])
                            _BillingChoicePill(
                              label: entry.$2,
                              selected: ledgerTypeDraft == entry.$1,
                              onTap: () =>
                                  updateSheet(() => ledgerTypeDraft = entry.$1),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 22),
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
    setState(() {
      if (_selectedTab == BillingWorkspaceTab.payments) {
        _paymentStatusFilter = applied
            ? payStatusDraft
            : _PaymentFilterStatus.all;
        _paymentModeFilter = applied ? payModeDraft : '';
      } else if (_selectedTab == BillingWorkspaceTab.dues) {
        _dueStatusFilter = applied ? dueStatusDraft : _DueFilterStatus.all;
      } else {
        _ledgerDirectionFilter = applied ? ledgerDirDraft : '';
        _ledgerEntryTypeFilter = applied ? ledgerTypeDraft : '';
      }
    });
    await _load(reset: true);
  }

  Future<void> _openCollectPaymentSheet({Map<String, dynamic>? item}) async {
    if (!widget.canCollectPayment) return;
    final prefill = item == null
        ? const <String, dynamic>{}
        : <String, dynamic>{
            'member_id':
                _billInt(item['member_id']) ??
                _billInt(_billMap(item['member'])['id']),
            'member_membership_id':
                _billInt(item['member_membership_id']) ??
                _billInt(_billMap(item['membership'])['id']) ??
                _billInt(item['id']),
          };

    final saved = await showCollectPaymentSheet(
      context,
      appUser: widget.appUser,
      repository: widget.repository,
      prefill: prefill,
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Payment recorded successfully.')),
        );
      await _load(reset: true);
    }
  }

  Future<void> _openNewLedgerEntrySheet() async {
    if (!widget.canCollectPayment) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (_) => _NewLedgerEntrySheet(repository: widget.repository),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Ledger entry recorded.')));
      await _load(reset: true);
    }
  }

  Future<void> _openMemberHistory(Map<String, dynamic> item) async {
    final member = _billMap(item['member']);
    final memberId = _billInt(item['member_id']) ?? _billInt(member['id']);
    if (memberId == null) return;
    await widget.onOpenMemberDetail({
      'id': memberId,
      'name':
          _billText(member['name']) ??
          _billText(item['member_name']) ??
          'Member',
      'email': _billText(member['email']) ?? '',
      'member_profile': {
        'current_membership_id':
            _billInt(item['member_membership_id']) ?? _billInt(item['id']),
      },
    });
  }

  Future<void> _shareInvoice(Map<String, dynamic> payment) async {
    final paymentId = _billInt(payment['id']);
    if (paymentId == null || _actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      final bytes = await widget.repository.fetchPaymentInvoice(paymentId);
      if (!mounted) return;
      final receipt =
          _billText(payment['receipt_number']) ?? 'payment-$paymentId';
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-invoice-$receipt.pdf',
        mimeType: 'application/pdf',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _reversePayment(Map<String, dynamic> payment) async {
    final paymentId = _billInt(payment['id']);
    if (paymentId == null || _actionBusy) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => DisposableControllerScope(
        controllers: [reasonController],
        child: AlertDialog(
          title: const Text('Reverse payment'),
          content: TextField(
            controller: reasonController,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Reason for reversal'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () =>
                  Navigator.pop(dialogContext, reasonController.text.trim()),
              child: const Text('Reverse payment'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    setState(() => _actionBusy = true);
    try {
      await widget.repository.reversePayment(paymentId, reason: reason);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Payment reversed.')));
      await _load(reset: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _reverseLedgerEntry(Map<String, dynamic> entry) async {
    final entryId = _billInt(entry['id']);
    if (entryId == null || _actionBusy) return;
    final reasonController = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => DisposableControllerScope(
        controllers: [reasonController],
        child: AlertDialog(
          title: const Text('Reverse ledger entry'),
          content: TextField(
            controller: reasonController,
            autofocus: true,
            minLines: 2,
            maxLines: 4,
            decoration: const InputDecoration(labelText: 'Reason *'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: () =>
                  Navigator.pop(dialogContext, reasonController.text.trim()),
              child: const Text('Reverse'),
            ),
          ],
        ),
      ),
    );
    if (reason == null || reason.isEmpty || !mounted) return;
    setState(() => _actionBusy = true);
    try {
      await widget.repository.reverseGymLedgerEntry(entryId, reason: reason);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Ledger entry reversed.')));
      await _load(reset: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _exportLedgerCsv() async {
    if (_ledgerExportBusy) return;
    setState(() => _ledgerExportBusy = true);
    try {
      final bytes = await widget.repository.exportGymLedgerEntries(
        filters: _queryParameters(),
      );
      final stamp = DateFormat('yyyy-MM-dd').format(indiaNow());
      await shareAdminExport(
        bytes: bytes,
        fileName: 'gym-finance-ledger-$stamp.csv',
        mimeType: 'text/csv',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _ledgerExportBusy = false);
    }
  }

  Widget _buildOverview(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final sectionTitle = switch (_selectedTab) {
      BillingWorkspaceTab.payments => 'Recorded payments',
      BillingWorkspaceTab.dues => 'Outstanding dues',
      BillingWorkspaceTab.ledger => 'Finance ledger',
    };
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final countSubtitle = _loading && _items.isEmpty
        ? 'Syncing billing records…'
        : '${_items.length} loaded records';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BillingSummaryStrip(
          pendingText: _summaryLoaded
              ? _formatBillCurrency(_pendingDuesTotal)
              : '—',
          overdueText: _summaryLoaded
              ? _formatBillCurrency(_overdueDuesTotal)
              : '—',
          dueMembersText: _summaryLoaded ? '$_dueMemberCount' : '—',
        ),
        const Divider(height: 1, color: AppColors.stroke),
        if (widget.canCollectPayment) ...[
          const SizedBox(height: 12),
          GradientButton(
            label: 'Collect Payment',
            icon: Icons.currency_rupee_rounded,
            expanded: true,
            onPressed: _openCollectPaymentSheet,
          ),
        ],
        const SizedBox(height: 12),
        AtlasPillTabBar(
          surface: AppColors.surfaceOverlay,
          borderColor: AppColors.stroke,
          expand: true,
          children: [
            AtlasPillTab(
              label: 'Payments',
              icon: Icons.payments_outlined,
              active: _selectedTab == BillingWorkspaceTab.payments,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                if (_selectedTab == BillingWorkspaceTab.payments) return;
                setState(() => _selectedTab = BillingWorkspaceTab.payments);
                _load(reset: true);
              },
            ),
            AtlasPillTab(
              label: 'Dues',
              icon: Icons.warning_amber_rounded,
              active: _selectedTab == BillingWorkspaceTab.dues,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                if (_selectedTab == BillingWorkspaceTab.dues) return;
                setState(() => _selectedTab = BillingWorkspaceTab.dues);
                _load(reset: true);
              },
            ),
            AtlasPillTab(
              label: 'Ledger',
              icon: Icons.account_balance_outlined,
              active: _selectedTab == BillingWorkspaceTab.ledger,
              activeColor: AppColors.primary,
              activeBorderColor: AppColors.primaryBright,
              inactiveColor: AppColors.textSecondary,
              compact: true,
              onTap: () {
                if (_selectedTab == BillingWorkspaceTab.ledger) return;
                setState(() => _selectedTab = BillingWorkspaceTab.ledger);
                _load(reset: true);
              },
            ),
          ],
        ),
        if (_selectedTab == BillingWorkspaceTab.ledger) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.stroke),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _BillMetricCell(
                          label: 'Inflow',
                          value: _formatBillCurrency(
                            _ledgerSummary['inflow'] ?? 0,
                          ),
                          valueColor: AppColors.success,
                        ),
                      ),
                      const VerticalDivider(width: 12, color: AppColors.stroke),
                      Expanded(
                        child: _BillMetricCell(
                          label: 'Outflow',
                          value: _formatBillCurrency(
                            _ledgerSummary['outflow'] ?? 0,
                          ),
                          valueColor: AppColors.error,
                        ),
                      ),
                      const VerticalDivider(width: 12, color: AppColors.stroke),
                      Expanded(
                        child: _BillMetricCell(
                          label: 'Net',
                          value: _formatBillCurrency(
                            _ledgerSummary['net'] ?? 0,
                          ),
                          valueColor: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                        ),
                        onPressed: _ledgerExportBusy ? null : _exportLedgerCsv,
                        icon: _ledgerExportBusy
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.download_rounded, size: 18),
                        label: const Text('Export CSV'),
                      ),
                    ),
                    if (widget.canCollectPayment) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 42),
                          ),
                          onPressed: _actionBusy
                              ? null
                              : _openNewLedgerEntrySheet,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('New entry'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sectionTitle, style: theme.titleLarge),
                  const SizedBox(height: 2),
                  Text(countSubtitle, style: theme.bodySmall),
                ],
              ),
            ),
            if (hasQueryOrFilter)
              TextButton(onPressed: _resetFilters, child: const Text('Reset')),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                onSubmitted: (_) => _load(reset: true),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: _selectedTab == BillingWorkspaceTab.ledger
                      ? 'Search ledger title, category, notes…'
                      : 'Search member name, email, or phone…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _searchController.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            _load(reset: true);
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            AdminHeaderActionButton(
              icon: Icons.tune_rounded,
              tooltip: 'Billing filters',
              count: _activeFilterCount,
              onTap: _openFilterSheet,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPaymentCard(BuildContext context, Map<String, dynamic> item) {
    final theme = Theme.of(context).textTheme;
    final member = _billMap(item['member']);
    final membership = _billMap(item['membership']);
    final plan = _billMap(membership['membership_plan']);
    final branch = _billMap(item['branch']);
    final collector = _billMap(item['collector']);

    final isReversed = item['status']?.toString().toLowerCase() == 'reversed';
    final statusLabel = isReversed
        ? 'Reversed'
        : _billTitleCase(
            (_billText(item['payment_status']) ?? 'paid').replaceAll('_', ' '),
          );
    final mode = (_billText(item['payment_mode']) ?? '--').toUpperCase();
    final dateText = _formatBillDate(item['payment_date'] ?? item['paid_at']);
    final receipt = _billText(item['receipt_number']);
    final collectorName = _billText(collector['name']);
    final notes = _billText(item['notes']);

    final memberName = _billText(member['name']) ?? 'Payment';

    return AttendanceEntryCard(
      icon: Icons.payments_outlined,
      leading: AttendanceMemberAvatar(member: member, name: memberName),
      title: memberName,
      subtitle:
          '${_billText(plan['name']) ?? 'Membership'} · ${_billText(branch['name']) ?? 'Gym-wide'}',
      badge: StatusBadge(label: statusLabel),
      onTap: () => _openMemberHistory(item),
      trailing: PopupMenuButton<_PaymentCardAction>(
        tooltip: 'Payment actions',
        enabled: !_actionBusy,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(
          Icons.more_horiz_rounded,
          color: AppColors.textSecondary,
        ),
        onSelected: (action) {
          switch (action) {
            case _PaymentCardAction.invoice:
              _shareInvoice(item);
            case _PaymentCardAction.history:
              _openMemberHistory(item);
            case _PaymentCardAction.reverse:
              _reversePayment(item);
          }
        },
        itemBuilder: (context) => [
          const PopupMenuItem(
            value: _PaymentCardAction.invoice,
            child: Row(
              children: [
                Icon(Icons.receipt_long_outlined, size: 18),
                SizedBox(width: 10),
                Text('Share invoice'),
              ],
            ),
          ),
          const PopupMenuItem(
            value: _PaymentCardAction.history,
            child: Row(
              children: [
                Icon(Icons.person_outline_rounded, size: 18),
                SizedBox(width: 10),
                Text('Member history'),
              ],
            ),
          ),
          if (widget.canCollectPayment &&
              item['status']?.toString().toLowerCase() == 'recorded')
            const PopupMenuItem(
              value: _PaymentCardAction.reverse,
              child: Row(
                children: [
                  Icon(Icons.undo_rounded, size: 18, color: AppColors.error),
                  SizedBox(width: 10),
                  Text(
                    'Reverse payment',
                    style: TextStyle(color: AppColors.error),
                  ),
                ],
              ),
            ),
        ],
      ),
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.stroke.withValues(alpha: 0.7),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Amount',
                      value: _formatBillCurrency(item['amount']),
                      valueColor: AppColors.primary,
                    ),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(label: 'Mode', value: mode),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(label: 'Date', value: dateText),
                  ),
                ],
              ),
            ),
          ),
          if (receipt != null ||
              membership['custom_fee_enabled'] == true ||
              collectorName != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (receipt != null)
                  _BillTagPill(
                    icon: Icons.tag_rounded,
                    label: receipt,
                    highlighted: false,
                  ),
                if (membership['custom_fee_enabled'] == true)
                  const _BillTagPill(
                    icon: Icons.tune_rounded,
                    label: 'Custom fee',
                    highlighted: true,
                  ),
                if (collectorName != null)
                  _BillTagPill(
                    icon: Icons.badge_outlined,
                    label: 'By $collectorName',
                    highlighted: false,
                  ),
              ],
            ),
          ],
          if (notes != null) ...[
            const SizedBox(height: 8),
            Text(
              notes,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDueCard(BuildContext context, Map<String, dynamic> item) {
    final member = _billMap(item['member']);
    final plan = _billMap(item['membership_plan']);
    final branch = _billMap(item['branch']);

    final dueAmount = _billDouble(item['due_amount']);
    final paymentStatus =
        _billText(item['payment_status'])?.toLowerCase() ?? 'pending';
    final isOverdue = paymentStatus == 'overdue';

    final memberName = _billText(member['name']) ?? 'Member due';

    return AttendanceEntryCard(
      icon: Icons.warning_amber_rounded,
      leading: AttendanceMemberAvatar(member: member, name: memberName),
      title: memberName,
      subtitle:
          '${_billText(plan['name']) ?? 'Membership'} · ${_billText(branch['name']) ?? 'Gym-wide'}',
      badge: StatusBadge(label: _billTitleCase(paymentStatus)),
      onTap: () => _openMemberHistory(item),
      trailing: PopupMenuButton<_DueCardAction>(
        tooltip: 'Due actions',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        icon: const Icon(
          Icons.more_horiz_rounded,
          color: AppColors.textSecondary,
        ),
        onSelected: (action) {
          switch (action) {
            case _DueCardAction.collect:
              _openCollectPaymentSheet(item: item);
            case _DueCardAction.history:
              _openMemberHistory(item);
          }
        },
        itemBuilder: (context) => [
          if (widget.canCollectPayment)
            const PopupMenuItem(
              value: _DueCardAction.collect,
              child: Row(
                children: [
                  Icon(Icons.currency_rupee_rounded, size: 18),
                  SizedBox(width: 10),
                  Text('Collect payment'),
                ],
              ),
            ),
          const PopupMenuItem(
            value: _DueCardAction.history,
            child: Row(
              children: [
                Icon(Icons.history_rounded, size: 18),
                SizedBox(width: 10),
                Text('Member history'),
              ],
            ),
          ),
        ],
      ),
      actions: widget.canCollectPayment
          ? Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => _openCollectPaymentSheet(item: item),
                icon: const Icon(Icons.currency_rupee_rounded, size: 17),
                label: const Text('Collect payment'),
              ),
            )
          : null,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.stroke.withValues(alpha: 0.7),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Payable',
                      value: _formatBillCurrency(item['final_payable_amount']),
                    ),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Paid',
                      value: _formatBillCurrency(item['amount_paid']),
                    ),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Due',
                      value: _formatBillCurrency(dueAmount),
                      valueColor: isOverdue
                          ? AppColors.error
                          : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _BillTagPill(
                icon: Icons.event_outlined,
                label: 'Due ${_formatBillDate(item['due_date'])}',
                highlighted: isOverdue,
              ),
              if (item['custom_fee_enabled'] == true)
                const _BillTagPill(
                  icon: Icons.tune_rounded,
                  label: 'Custom fee',
                  highlighted: false,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLedgerCard(BuildContext context, Map<String, dynamic> entry) {
    final theme = Theme.of(context).textTheme;
    final branch = _billMap(entry['branch']);
    final direction = (_billText(entry['direction']) ?? 'outflow')
        .toLowerCase();
    final isInflow = direction == 'inflow';
    final entryType = _billTitleCase(_billText(entry['entry_type']) ?? 'entry');
    final category = _billText(entry['category']) ?? 'Uncategorized';
    final branchName = _billText(branch['name']) ?? 'Gym wide';
    final canReverse =
        widget.canCollectPayment &&
        entry['status'] == 'posted' &&
        entry['source_type'] == 'manual';

    return AttendanceEntryCard(
      icon: isInflow ? Icons.south_west_rounded : Icons.north_east_rounded,
      title: _billText(entry['title']) ?? 'Ledger entry',
      subtitle: '$entryType · $category · $branchName',
      badge: StatusBadge(label: isInflow ? 'Money in' : 'Money out'),
      trailing: canReverse
          ? PopupMenuButton<String>(
              tooltip: 'Ledger actions',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(
                Icons.more_horiz_rounded,
                color: AppColors.textSecondary,
              ),
              onSelected: (_) => _reverseLedgerEntry(entry),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'reverse',
                  child: Row(
                    children: [
                      Icon(
                        Icons.undo_rounded,
                        size: 18,
                        color: AppColors.error,
                      ),
                      SizedBox(width: 10),
                      Text(
                        'Reverse entry',
                        style: TextStyle(color: AppColors.error),
                      ),
                    ],
                  ),
                ),
              ],
            )
          : null,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.surfaceSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.stroke.withValues(alpha: 0.7),
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Amount',
                      value: _formatBillCurrency(entry['amount']),
                      valueColor: isInflow
                          ? AppColors.success
                          : AppColors.error,
                    ),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Balance',
                      value: entry['running_balance'] != null
                          ? _formatBillCurrency(entry['running_balance'])
                          : '--',
                    ),
                  ),
                  const VerticalDivider(width: 16, color: AppColors.stroke),
                  Expanded(
                    child: _BillMetricCell(
                      label: 'Status',
                      value: _billTitleCase(
                        _billText(entry['status']) ?? 'posted',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _BillTagPill(
                icon: Icons.schedule_rounded,
                label: _formatBillDateTime(entry['occurred_at']),
                highlighted: false,
              ),
              if (_billText(entry['reference']) != null)
                _BillTagPill(
                  icon: Icons.tag_rounded,
                  label: 'Ref ${entry['reference']}',
                  highlighted: false,
                ),
            ],
          ),
          if (_billText(entry['description']) != null) ...[
            const SizedBox(height: 8),
            Text(
              _billText(entry['description'])!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final emptyTitle = switch (_selectedTab) {
      BillingWorkspaceTab.payments =>
        hasQueryOrFilter ? 'No matching payments' : 'No payments recorded',
      BillingWorkspaceTab.dues =>
        hasQueryOrFilter ? 'No matching dues' : 'No pending dues',
      BillingWorkspaceTab.ledger =>
        hasQueryOrFilter
            ? 'No matching ledger entries'
            : 'No ledger entries yet',
    };

    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: CustomScrollView(
        key: const PageStorageKey('billing-workspace'),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: _buildOverview(context)),
          const SliverToBoxAdapter(child: SizedBox(height: 14)),
          if (_loading && _items.isEmpty)
            const SliverToBoxAdapter(
              child: LoadingState(label: 'Loading billing records…'),
            )
          else if (_isBillingPermissionDenied(_error))
            const SliverToBoxAdapter(
              child: EmptyState(
                title: 'Billing access restricted',
                message:
                    'Your current role needs billing permissions to view payments and dues.',
                icon: Icons.lock_outline_rounded,
              ),
            )
          else if (_error != null && _items.isEmpty)
            SliverToBoxAdapter(
              child: ErrorState(
                message: _error!,
                onRetry: () => _load(reset: true),
              ),
            )
          else if (_items.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: emptyTitle,
                message: hasQueryOrFilter
                    ? 'Try clearing search keywords or active filters.'
                    : 'Records will appear here automatically as billing activity occurs.',
                icon: Icons.payments_outlined,
                action: hasQueryOrFilter
                    ? OutlinedButton(
                        onPressed: _resetFilters,
                        child: const Text('Clear filters'),
                      )
                    : null,
              ),
            )
          else ...[
            SliverList.builder(
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final item = _items[index];
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: (!_hasMore && index == _items.length - 1) ? 28 : 12,
                  ),
                  child: switch (_selectedTab) {
                    BillingWorkspaceTab.payments => _buildPaymentCard(
                      context,
                      item,
                    ),
                    BillingWorkspaceTab.dues => _buildDueCard(context, item),
                    BillingWorkspaceTab.ledger => _buildLedgerCard(
                      context,
                      item,
                    ),
                  },
                );
              },
            ),
            if (_hasMore)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 28),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: _loading
                          ? null
                          : () {
                              setState(() => _page += 1);
                              _load();
                            },
                      child: Text(_loading ? 'Loading…' : 'Load more'),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BillingSummaryStrip extends StatelessWidget {
  const _BillingSummaryStrip({
    required this.pendingText,
    required this.overdueText,
    required this.dueMembersText,
  });

  final String pendingText;
  final String overdueText;
  final String dueMembersText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;

    Widget buildColumn(String label, String value) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, maxLines: 1, style: theme.headlineMedium),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                style: theme.bodySmall,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildColumn('Pending dues', pendingText),
            const VerticalDivider(width: 1, color: AppColors.stroke),
            buildColumn('Overdue', overdueText),
            const VerticalDivider(width: 1, color: AppColors.stroke),
            buildColumn('Due members', dueMembersText),
          ],
        ),
      ),
    );
  }
}

class _BillMetricCell extends StatelessWidget {
  const _BillMetricCell({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.bodySmall?.copyWith(
            color: AppColors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: theme.titleSmall?.copyWith(
              color: valueColor ?? AppColors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _BillTagPill extends StatelessWidget {
  const _BillTagPill({
    required this.icon,
    required this.label,
    required this.highlighted,
  });

  final IconData icon;
  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final fg = highlighted ? AppColors.primary : AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: highlighted
            ? AppColors.primary.withValues(alpha: 0.10)
            : AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: highlighted
              ? AppColors.primary.withValues(alpha: 0.24)
              : AppColors.stroke,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: fg),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.labelSmall?.copyWith(
              color: highlighted ? AppColors.primary : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _BillingChoicePill extends StatelessWidget {
  const _BillingChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        constraints: const BoxConstraints(minHeight: 44),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primary.withValues(alpha: 0.10)
              : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.stroke,
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: selected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.labelLarge?.copyWith(
                color: selected ? AppColors.primary : AppColors.textPrimary,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool?> showCollectPaymentSheet(
  BuildContext context, {
  required AppUser appUser,
  required AdminRepository repository,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _CollectPaymentSheet(
    appUser: appUser,
    repository: repository,
    prefill: prefill,
  ),
);

class _CollectPaymentSheet extends StatefulWidget {
  const _CollectPaymentSheet({
    required this.appUser,
    required this.repository,
    required this.prefill,
  });

  final AppUser appUser;
  final AdminRepository repository;
  final Map<String, dynamic> prefill;

  @override
  State<_CollectPaymentSheet> createState() => _CollectPaymentSheetState();
}

class _CollectPaymentSheetState extends State<_CollectPaymentSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _amountController;
  late final TextEditingController _dateController;
  late final TextEditingController _notesController;

  List<Map<String, dynamic>> _members = const [];
  List<Map<String, dynamic>> _dueMemberships = const [];
  List<Map<String, dynamic>> _history = const [];
  Map<String, dynamic> _membershipDetail = const {};

  int? _selectedMemberId;
  int? _selectedMembershipId;
  String _paymentMode = 'cash';

  bool _loadingOptions = true;
  String? _optionsError;
  bool _saving = false;
  String? _submitError;

  Map<String, dynamic> get _rosterMember =>
      _billMap(widget.prefill['roster_member']);

  bool get _canCollect =>
      widget.appUser.activeRole == 'gym_owner' ||
      widget.appUser.activeRole == 'branch_manager' ||
      widget.appUser.hasAnyPermission(const [
        'payment.manage',
        'collect_payment',
      ]);

  @override
  void initState() {
    super.initState();
    _selectedMemberId = _billInt(widget.prefill['member_id']);
    _selectedMembershipId = _billInt(widget.prefill['member_membership_id']);
    _paymentMode = _billText(widget.prefill['payment_mode']) ?? 'cash';

    _amountController = TextEditingController(
      text: _billText(widget.prefill['amount']) ?? '',
    );
    _dateController = TextEditingController(
      text:
          _billText(widget.prefill['payment_date']) ??
          DateFormat('yyyy-MM-dd').format(indiaNow()),
    );
    _notesController = TextEditingController(
      text: _billText(widget.prefill['notes']) ?? '',
    );

    _loadOptions();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _dateController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loadingOptions = true;
      _optionsError = null;
    });

    try {
      final rosterMember = _rosterMember;
      final memberSearch =
          _billText(rosterMember['email']) ?? _billText(rosterMember['name']);
      final results = await Future.wait([
        if (rosterMember.isEmpty)
          widget.repository.fetchCollection('/gym/members', perPage: 100)
        else
          Future.value(
            PaginatedResponse(
              items: [rosterMember],
              currentPage: 1,
              lastPage: 1,
              total: 1,
            ),
          ),
        widget.repository.fetchGymDues(
          page: 1,
          perPage: 100,
          queryParameters: memberSearch == null
              ? null
              : {'member_search': memberSearch},
        ),
      ]);
      if (!mounted) return;

      final loadedMembers = List<Map<String, dynamic>>.from(results[0].items);
      final dueMemberships = List<Map<String, dynamic>>.from(results[1].items);

      if (_selectedMembershipId != null &&
          !dueMemberships.any(
            (m) => _billInt(m['id']) == _selectedMembershipId,
          )) {
        try {
          final detail = await widget.repository.fetchMembershipDetail(
            _selectedMembershipId!,
          );
          final membership = _billMap(detail['member_membership'] ?? detail);
          if (membership['id'] != null) {
            dueMemberships.insert(0, membership);
          }
        } catch (_) {
          // Ignore if unavailable.
        }
      }

      final seenMemberIds = loadedMembers
          .map((m) => _billInt(m['id']))
          .whereType<int>()
          .toSet();
      for (final due in dueMemberships) {
        final memberMap = _billMap(due['member']);
        final mId = _membershipMemberId(due);
        if (mId != null && seenMemberIds.add(mId)) {
          loadedMembers.add({
            'id': mId,
            'name':
                _billText(memberMap['name']) ??
                _billText(due['member_name']) ??
                'Member',
          });
        }
      }

      if (!mounted) return;
      setState(() {
        _members = loadedMembers;
        _dueMemberships = dueMemberships;
        _loadingOptions = false;
      });

      if (_selectedMemberId == null && _selectedMembershipId != null) {
        for (final m in _dueMemberships) {
          if (_billInt(m['id']) == _selectedMembershipId) {
            setState(() => _selectedMemberId = _membershipMemberId(m));
            break;
          }
        }
      }

      if (_selectedMembershipId != null) {
        await _loadMembershipContext(_selectedMembershipId!);
      } else if (_selectedMemberId != null) {
        final eligible = _availableMemberships();
        if (eligible.length == 1) {
          final mId = _billInt(eligible.single['id']);
          if (mId != null) {
            setState(() => _selectedMembershipId = mId);
            await _loadMembershipContext(mId);
          }
        }
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingOptions = false;
        _optionsError = userFacingError(error);
      });
    }
  }

  List<Map<String, dynamic>> _availableMemberships() {
    final memberId = _selectedMemberId;
    if (memberId == null) return const [];
    return _dueMemberships
        .where((m) => _membershipMemberId(m) == memberId)
        .toList();
  }

  Future<void> _loadMembershipContext(int membershipId) async {
    try {
      final results = await Future.wait<Object?>([
        widget.repository.fetchMembershipDetail(membershipId),
        widget.repository
            .fetchPaymentHistory(membershipId)
            .catchError((_) => const <Map<String, dynamic>>[]),
      ]);
      if (!mounted || _selectedMembershipId != membershipId) return;
      final detail = _billMap(results[0]);
      final history = results[1] as List<Map<String, dynamic>>;
      setState(() {
        _membershipDetail = _billMap(detail['member_membership'] ?? detail);
        _history = history;
      });
    } catch (error) {
      if (!mounted || _selectedMembershipId != membershipId) return;
      setState(() => _submitError = userFacingError(error));
    }
  }

  Future<void> _pickDate() async {
    if (_saving || !_canCollect) return;
    final parsed = tryParseIndiaDate(_dateController.text.trim());
    final picked = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: parsed ?? indiaNow(),
      firstDate: DateTime(2020),
      lastDate: indiaNow().add(const Duration(days: 365)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dateController.text = DateFormat('yyyy-MM-dd').format(picked);
    });
  }

  Future<void> _submit() async {
    if (_saving || !_canCollect) return;
    setState(() => _submitError = null);

    if (_selectedMembershipId == null ||
        !_availableMemberships().any(
          (m) => _billInt(m['id']) == _selectedMembershipId,
        )) {
      setState(
        () => _submitError = 'Select an unpaid membership for this member.',
      );
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0;
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);

    try {
      await widget.repository.collectGymPayment({
        'member_membership_id': _selectedMembershipId,
        'member_id': _selectedMemberId,
        'amount': amount,
        'payment_mode': _paymentMode,
        'payment_date': _dateController.text.trim(),
        'notes': _notesController.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = userFacingError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final availableMemberships = _availableMemberships();
    final safeMemberId =
        _members.any((m) => _billInt(m['id']) == _selectedMemberId)
        ? _selectedMemberId
        : null;
    final safeMembershipId =
        availableMemberships.any(
          (m) => _billInt(m['id']) == _selectedMembershipId,
        )
        ? _selectedMembershipId
        : null;

    final rosterMember = _rosterMember;
    final remainingDue = _billDouble(_membershipDetail['due_amount']);

    return MemberTaskSheet(
      title: 'Collect payment',
      busy: _saving,
      formKey: _formKey,
      sections: [
        if (rosterMember.isNotEmpty) ...[
          MemberSheetRecipient(member: rosterMember),
          const SizedBox(height: 16),
        ],
        MemberSheetPanel(
          title: 'Membership balance',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_loadingOptions)
                const LoadingState(label: 'Loading billing options…')
              else if (_optionsError != null)
                ErrorState(message: _optionsError!, onRetry: _loadOptions)
              else ...[
                if (rosterMember.isEmpty) ...[
                  DropdownButtonFormField<int>(
                    initialValue: safeMemberId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Member',
                      prefixIcon: Icon(Icons.person_outline_rounded),
                    ),
                    items: [
                      for (final member in _members)
                        if (_billInt(member['id']) != null)
                          DropdownMenuItem<int>(
                            value: _billInt(member['id'])!,
                            child: Text(
                              _billText(member['name']) ?? 'Member',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: _canCollect && !_saving
                        ? (value) async {
                            setState(() {
                              _selectedMemberId = value;
                              _selectedMembershipId = null;
                              _membershipDetail = const {};
                              _history = const [];
                              _submitError = null;
                            });
                            final eligible = _availableMemberships();
                            if (eligible.length == 1) {
                              final mId = _billInt(eligible.single['id']);
                              if (mId != null) {
                                setState(() => _selectedMembershipId = mId);
                                await _loadMembershipContext(mId);
                              }
                            }
                          }
                        : null,
                  ),
                  const SizedBox(height: 14),
                ],
                DropdownButtonFormField<int>(
                  key: ValueKey((safeMemberId, safeMembershipId)),
                  initialValue: safeMembershipId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Unpaid membership',
                    prefixIcon: const Icon(Icons.workspace_premium_outlined),
                    helperText:
                        safeMemberId != null && availableMemberships.isEmpty
                        ? 'This member has no unpaid memberships in this list.'
                        : null,
                    helperMaxLines: 2,
                  ),
                  items: [
                    for (final m in availableMemberships)
                      if (_billInt(m['id']) != null)
                        DropdownMenuItem<int>(
                          value: _billInt(m['id'])!,
                          child: Text(
                            '${_billText(_billMap(m['membership_plan'])['name']) ?? 'Plan'} · ${_formatBillCurrency(m['due_amount'])} due',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: _canCollect && !_saving
                      ? (value) async {
                          setState(() {
                            _selectedMembershipId = value;
                            _membershipDetail = const {};
                            _history = const [];
                            _submitError = null;
                          });
                          if (value != null) {
                            await _loadMembershipContext(value);
                          }
                        }
                      : null,
                ),
              ],
              if (_membershipDetail.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: _BillMetricCell(
                                label: 'Final payable',
                                value: _formatBillCurrency(
                                  _membershipDetail['final_payable_amount'],
                                ),
                              ),
                            ),
                            const VerticalDivider(
                              width: 12,
                              color: AppColors.stroke,
                            ),
                            Expanded(
                              child: _BillMetricCell(
                                label: 'Paid',
                                value: _formatBillCurrency(
                                  _membershipDetail['amount_paid'],
                                ),
                              ),
                            ),
                            const VerticalDivider(
                              width: 12,
                              color: AppColors.stroke,
                            ),
                            Expanded(
                              child: _BillMetricCell(
                                label: 'Due',
                                value: _formatBillCurrency(remainingDue),
                                valueColor: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (remainingDue > 0) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _saving
                                ? null
                                : () {
                                    _amountController.text =
                                        remainingDue ==
                                            remainingDue.truncateToDouble()
                                        ? remainingDue.toInt().toString()
                                        : remainingDue.toString();
                                  },
                            child: Text(
                              'Fill due (${_formatBillCurrency(remainingDue)})',
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        if (safeMembershipId != null && _optionsError == null) ...[
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Payment details',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _amountController,
                  enabled: _canCollect && !_saving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Amount (Rs)',
                    prefixIcon: Icon(Icons.currency_rupee_rounded),
                  ),
                  validator: (value) {
                    final amount = double.tryParse((value ?? '').trim()) ?? 0;
                    if (amount <= 0) {
                      return 'Enter a payment amount greater than zero';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Text('Payment mode', style: theme.labelLarge),
                const SizedBox(height: 8),
                AtlasPillTabBar(
                  surface: AppColors.surfaceSoft,
                  borderColor: AppColors.stroke,
                  expand: true,
                  children: [
                    for (final mode in const [
                      ('cash', 'Cash', Icons.payments_outlined),
                      ('upi', 'UPI', Icons.qr_code_rounded),
                      ('card', 'Card', Icons.credit_card_rounded),
                      ('bank', 'Bank', Icons.account_balance_outlined),
                    ])
                      AtlasPillTab(
                        label: mode.$2,
                        icon: mode.$3,
                        active: _paymentMode == mode.$1,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        compact: true,
                        onTap: () {
                          if (_canCollect && !_saving) {
                            setState(() => _paymentMode = mode.$1);
                          }
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _dateController,
                  readOnly: true,
                  onTap: _pickDate,
                  decoration: const InputDecoration(
                    labelText: 'Payment date',
                    prefixIcon: Icon(Icons.calendar_today_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: _notesController,
                  enabled: _canCollect && !_saving,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    prefixIcon: Icon(Icons.notes_rounded),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_history.isNotEmpty) ...[
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Recent payments',
            child: Column(
              children: [
                for (final p in _history.take(3))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${(_billText(p['payment_mode']) ?? 'Payment').toUpperCase()} · ${_formatBillDateTime(p['payment_date'] ?? p['paid_at'])}',
                              style: theme.bodySmall,
                            ),
                          ),
                          Text(
                            _formatBillCurrency(p['amount']),
                            style: theme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (!_canCollect) ...[
          const SizedBox(height: 14),
          const EmptyState(
            title: 'Collection disabled',
            message:
                'Your role requires collect_payment permission to record payments.',
            icon: Icons.lock_outline_rounded,
          ),
        ],
        if (_submitError != null) ...[
          const SizedBox(height: 14),
          Semantics(
            liveRegion: true,
            child: Text(
              _submitError!,
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
      footer: GradientButton(
        label: _saving ? 'Recording…' : 'Record payment',
        icon: Icons.payments_outlined,
        expanded: true,
        loading: _saving,
        onPressed:
            _saving ||
                !_canCollect ||
                _loadingOptions ||
                _optionsError != null ||
                safeMembershipId == null
            ? null
            : _submit,
      ),
    );
  }
}

class _NewLedgerEntrySheet extends StatefulWidget {
  const _NewLedgerEntrySheet({required this.repository});

  final AdminRepository repository;

  @override
  State<_NewLedgerEntrySheet> createState() => _NewLedgerEntrySheetState();
}

class _NewLedgerEntrySheetState extends State<_NewLedgerEntrySheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _categoryController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _referenceController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  late final TextEditingController _occurredAtController;

  List<Map<String, dynamic>> _branches = const [];
  String _entryType = 'expense';
  String _direction = 'outflow';
  String _paymentMode = 'cash';
  int? _branchId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _branchId = widget.repository.activeBranchId;
    _occurredAtController = TextEditingController(
      text: DateFormat('yyyy-MM-dd HH:mm:ss').format(indiaNow()),
    );
    _loadBranches();
  }

  @override
  void dispose() {
    _categoryController.dispose();
    _titleController.dispose();
    _amountController.dispose();
    _referenceController.dispose();
    _descriptionController.dispose();
    _occurredAtController.dispose();
    super.dispose();
  }

  Future<void> _loadBranches() async {
    try {
      final resp = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (!mounted) return;
      setState(() {
        _branches = resp.items;
        if (!_branches.any((b) => _billInt(b['id']) == _branchId)) {
          _branchId = null;
        }
      });
    } catch (_) {
      // Optional branch list.
    }
  }

  Future<void> _pickOccurredAt() async {
    if (_saving) return;
    final parsed =
        tryParseIndiaDate(_occurredAtController.text.trim()) ?? indiaNow();
    final pickedDate = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: parsed,
      firstDate: DateTime(2020),
      lastDate: indiaNow().add(const Duration(days: 365)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(parsed),
    );
    if (!mounted) return;
    final combined = indiaDateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime?.hour ?? parsed.hour,
      pickedTime?.minute ?? parsed.minute,
    );
    setState(() {
      _occurredAtController.text = DateFormat(
        'yyyy-MM-dd HH:mm:ss',
      ).format(combined);
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _saving = true);
    try {
      await widget.repository.createGymLedgerEntry({
        'entry_type': _entryType,
        if (_entryType == 'adjustment') 'adjustment_direction': _direction,
        'category': _categoryController.text.trim(),
        'title': _titleController.text.trim(),
        'amount': double.parse(_amountController.text.trim()),
        'payment_mode': _paymentMode,
        'occurred_at': _occurredAtController.text.trim(),
        if (_referenceController.text.trim().isNotEmpty)
          'reference': _referenceController.text.trim(),
        'description': _descriptionController.text.trim(),
        if (_branchId != null) 'branch_id': _branchId,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = userFacingError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'New ledger entry',
        busy: _saving,
        child: Column(
          children: [
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  children: [
                    Text('Entry classification', style: theme.titleMedium),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final opt in const [
                          ('expense', 'Expense'),
                          ('other_income', 'Other income'),
                          ('refund', 'Refund'),
                          ('adjustment', 'Adjustment'),
                        ])
                          _BillingChoicePill(
                            label: opt.$2,
                            selected: _entryType == opt.$1,
                            onTap: () {
                              if (!_saving) {
                                setState(() => _entryType = opt.$1);
                              }
                            },
                          ),
                      ],
                    ),
                    if (_entryType == 'adjustment') ...[
                      const SizedBox(height: 14),
                      AtlasPillTabBar(
                        surface: AppColors.surfaceSoft,
                        borderColor: AppColors.stroke,
                        expand: true,
                        children: [
                          AtlasPillTab(
                            label: 'Money in',
                            icon: Icons.south_west_rounded,
                            active: _direction == 'inflow',
                            activeColor: AppColors.primary,
                            activeBorderColor: AppColors.primaryBright,
                            inactiveColor: AppColors.textSecondary,
                            compact: true,
                            onTap: () => setState(() => _direction = 'inflow'),
                          ),
                          AtlasPillTab(
                            label: 'Money out',
                            icon: Icons.north_east_rounded,
                            active: _direction == 'outflow',
                            activeColor: AppColors.primary,
                            activeBorderColor: AppColors.primaryBright,
                            inactiveColor: AppColors.textSecondary,
                            compact: true,
                            onTap: () => setState(() => _direction = 'outflow'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _titleController,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Title *',
                        prefixIcon: Icon(Icons.title_rounded),
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Enter a title' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _categoryController,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Category *',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Enter a category' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _amountController,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount (Rs) *',
                        prefixIcon: Icon(Icons.currency_rupee_rounded),
                      ),
                      validator: (v) =>
                          (double.tryParse((v ?? '').trim()) ?? 0) <= 0
                          ? 'Enter an amount > 0'
                          : null,
                    ),
                    const SizedBox(height: 14),
                    Text('Payment mode', style: theme.labelLarge),
                    const SizedBox(height: 8),
                    AtlasPillTabBar(
                      surface: AppColors.surfaceSoft,
                      borderColor: AppColors.stroke,
                      expand: true,
                      children: [
                        for (final m in const [
                          ('cash', 'Cash', Icons.payments_outlined),
                          ('upi', 'UPI', Icons.qr_code_rounded),
                          ('card', 'Card', Icons.credit_card_rounded),
                          ('bank', 'Bank', Icons.account_balance_outlined),
                        ])
                          AtlasPillTab(
                            label: m.$2,
                            icon: m.$3,
                            active: _paymentMode == m.$1,
                            activeColor: AppColors.primary,
                            activeBorderColor: AppColors.primaryBright,
                            inactiveColor: AppColors.textSecondary,
                            compact: true,
                            onTap: () => setState(() => _paymentMode = m.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _occurredAtController,
                      readOnly: true,
                      onTap: _pickOccurredAt,
                      decoration: const InputDecoration(
                        labelText: 'Date & time *',
                        prefixIcon: Icon(Icons.calendar_today_outlined),
                      ),
                    ),
                    if (_branches.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int?>(
                        initialValue: _branchId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Branch',
                          prefixIcon: Icon(Icons.storefront_outlined),
                        ),
                        items: [
                          const DropdownMenuItem<int?>(
                            value: null,
                            child: Text('Gym wide'),
                          ),
                          for (final b in _branches)
                            if (_billInt(b['id']) != null)
                              DropdownMenuItem<int?>(
                                value: _billInt(b['id'])!,
                                child: Text(_billText(b['name']) ?? 'Branch'),
                              ),
                        ],
                        onChanged: _saving
                            ? null
                            : (v) => setState(() => _branchId = v),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _referenceController,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: 'Reference / receipt # (optional)',
                        prefixIcon: Icon(Icons.tag_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _descriptionController,
                      enabled: !_saving,
                      minLines: 2,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Description (optional)',
                        prefixIcon: Icon(Icons.notes_rounded),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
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
            ),
            const Divider(height: 1, color: AppColors.stroke),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: GradientButton(
                label: _saving ? 'Saving…' : 'Record entry',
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
}
