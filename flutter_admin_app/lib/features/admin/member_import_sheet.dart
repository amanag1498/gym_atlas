import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_file_export.dart';
import 'admin_repository.dart';

const _sampleCsvHeader =
    'name,email,phone,gender,goal,branch,membership_plan,start_date,trainer';
const _sampleCsvRow =
    'Riya Sharma,riya@example.com,9876543210,female,Weight loss,Main Branch,Annual Plan,2026-04-01,';

int? _asInt(Object? raw) {
  if (raw is num) return raw.toInt();
  return int.tryParse(raw?.toString() ?? '');
}

List<String> _stringList(Object? raw) {
  if (raw is List) {
    return raw
        .map((item) => item?.toString().trim() ?? '')
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final single = raw?.toString().trim() ?? '';
  return single.isEmpty ? const [] : [single];
}

Future<bool> showMemberCsvImportSheet({
  required BuildContext context,
  required AdminRepository repository,
}) async {
  final imported = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => _MemberCsvImportSheet(repository: repository),
  );
  return imported == true;
}

class _MemberCsvImportSheet extends StatefulWidget {
  const _MemberCsvImportSheet({required this.repository});

  final AdminRepository repository;

  @override
  State<_MemberCsvImportSheet> createState() => _MemberCsvImportSheetState();
}

class _MemberCsvImportSheetState extends State<_MemberCsvImportSheet> {
  final TextEditingController _csvController = TextEditingController();
  Map<String, dynamic>? _preview;
  bool _previewing = false;
  bool _confirming = false;
  String? _errorMessage;

  @override
  void dispose() {
    _csvController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final summary = Map<String, dynamic>.from(
      _preview?['summary'] as Map? ?? _preview ?? const {},
    );
    final rows =
        (_preview?['rows'] as List<dynamic>? ?? const [])
            .whereType<Map>()
            .map(Map<String, dynamic>.from)
            .toList();
    final token =
        (_preview?['preview_token'] ?? _preview?['token'] ?? '')
            .toString()
            .trim();

    final total =
        _asInt(summary['total'] ?? summary['total_rows']) ?? rows.length;
    final ready =
        _asInt(
          summary['ready'] ?? summary['ready_count'] ?? summary['valid'],
        ) ??
        rows
            .where(
              (row) =>
                  row['status']?.toString() == 'ready' ||
                  row['is_ready'] == true,
            )
            .length;
    final duplicates =
        _asInt(summary['duplicates'] ?? summary['duplicate_count']) ??
        rows
            .where((row) => row['status']?.toString() == 'duplicate')
            .length;
    final errors =
        _asInt(
          summary['errors'] ?? summary['error_count'] ?? summary['invalid'],
        ) ??
        rows
            .where(
              (row) =>
                  row['status']?.toString() == 'error' ||
                  _stringList(row['errors']).isNotEmpty,
            )
            .length;
    final warnings =
        _asInt(summary['warnings'] ?? summary['warning_count']) ??
        rows.where((row) => _stringList(row['warnings']).isNotEmpty).length;

    return FitModalSurface(
      title: 'Import Members from CSV',
      subtitle:
          'Paste CSV rows, validate duplicates and plans, then import ready members.',
      icon: Icons.upload_file_rounded,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PremiumCard(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expected CSV header',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.stroke),
                      ),
                      child: SelectableText(
                        _sampleCsvHeader,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _previewing || _confirming
                              ? null
                              : () {
                                  final current = _csvController.text.trim();
                                  setState(() {
                                    _csvController.text = current.isEmpty
                                        ? '$_sampleCsvHeader\n'
                                        : current.startsWith('name,')
                                        ? current
                                        : '$_sampleCsvHeader\n$current';
                                    _csvController.selection =
                                        TextSelection.collapsed(
                                          offset: _csvController.text.length,
                                        );
                                    _preview = null;
                                    _errorMessage = null;
                                  });
                                },
                          icon: const Icon(
                            Icons.playlist_add_rounded,
                            size: 18,
                          ),
                          label: const Text('Paste sample header'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _previewing || _confirming
                              ? null
                              : () async {
                                  final clip = await Clipboard.getData(
                                    'text/plain',
                                  );
                                  final text = clip?.text ?? '';
                                  if (text.trim().isEmpty || !mounted) {
                                    return;
                                  }
                                  setState(() {
                                    _csvController.text = text;
                                    _preview = null;
                                    _errorMessage = null;
                                  });
                                },
                          icon: const Icon(
                            Icons.content_paste_rounded,
                            size: 18,
                          ),
                          label: const Text('Paste from Clipboard'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _previewing || _confirming
                              ? null
                              : () async {
                                  final messenger = ScaffoldMessenger.maybeOf(
                                    context,
                                  );
                                  try {
                                    await shareAdminExport(
                                      bytes: Uint8List.fromList(
                                        utf8.encode(
                                          '$_sampleCsvHeader\n$_sampleCsvRow\n',
                                        ),
                                      ),
                                      fileName: 'gym_members_sample.csv',
                                      mimeType: 'text/csv',
                                    );
                                  } catch (error) {
                                    messenger?.showSnackBar(
                                      SnackBar(
                                        content: Text(userFacingError(error)),
                                      ),
                                    );
                                  }
                                },
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Download Sample CSV'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _csvController,
                minLines: 6,
                maxLines: 10,
                decoration: const InputDecoration(
                  labelText: 'CSV content *',
                  hintText:
                      'name,email,phone,gender,goal,branch,membership_plan,start_date,trainer\nRiya Sharma,riya@example.com,9876543210,female,Weight loss,Main Branch,Annual Plan,2026-04-01,',
                  alignLabelWithHint: true,
                ),
                onChanged: (_) {
                  setState(() {
                    _preview = null;
                    _errorMessage = null;
                  });
                },
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          _previewing ||
                              _confirming ||
                              _csvController.text.trim().isEmpty
                          ? null
                          : () async {
                              setState(() {
                                _previewing = true;
                                _errorMessage = null;
                              });
                              try {
                                final response = await widget.repository
                                    .previewMemberCsvImport(
                                      csvText: _csvController.text,
                                    );
                                if (!mounted) return;
                                setState(() {
                                  _preview = response;
                                  _previewing = false;
                                });
                              } catch (error) {
                                if (!mounted) return;
                                setState(() {
                                  _errorMessage = userFacingError(error);
                                  _previewing = false;
                                });
                              }
                            },
                      icon: _previewing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fact_check_outlined),
                      label: Text(
                        _previewing ? 'Validating CSV...' : 'Preview Import',
                      ),
                    ),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.error.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                  ),
                ),
              ],
              if (_preview != null) ...[
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    StatusBadge(label: 'Total: $total', color: AppColors.primary),
                    StatusBadge(label: 'Ready: $ready', color: AppColors.success),
                    StatusBadge(
                      label: 'Duplicates: $duplicates',
                      color: AppColors.warning,
                    ),
                    StatusBadge(label: 'Errors: $errors', color: AppColors.error),
                    StatusBadge(
                      label: 'Warnings: $warnings',
                      color: AppColors.accentAmber,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (rows.isNotEmpty) ...[
                  Text(
                    'Row validation (${rows.length})',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  ...rows.asMap().entries.map((entry) {
                    final index = entry.key;
                    final row = entry.value;
                    final rowNum =
                        row['row_number'] ?? row['line'] ?? (index + 1);
                    final inputMap = row['input'] is Map
                        ? Map<String, dynamic>.from(row['input'] as Map)
                        : null;
                    final normalizedMap = row['normalized'] is Map
                        ? Map<String, dynamic>.from(row['normalized'] as Map)
                        : null;
                    final dataMap = row['data'] is Map
                        ? Map<String, dynamic>.from(row['data'] as Map)
                        : null;
                    String? pickField(List<String> keys) {
                      for (final source in <Map<String, dynamic>?>[
                        inputMap,
                        normalizedMap,
                        dataMap,
                        row,
                      ]) {
                        if (source == null) continue;
                        for (final key in keys) {
                          final value = source[key]?.toString().trim() ?? '';
                          if (value.isNotEmpty) return value;
                        }
                      }
                      return null;
                    }

                    final rowName = pickField(const ['name']) ?? 'Row $rowNum';
                    final rowContact = [
                      pickField(const ['email']),
                      pickField(const ['phone']),
                      pickField(const ['branch', 'branch_name']),
                    ].whereType<String>().where((v) => v.isNotEmpty).join(' · ');
                    final status =
                        row['status']?.toString() ??
                        (_stringList(row['errors']).isNotEmpty
                            ? 'error'
                            : 'ready');
                    final rowErrors = _stringList(row['errors']);
                    final rowWarnings = _stringList(row['warnings']);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                      child: PremiumCard(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '#$rowNum · $rowName',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleSmall,
                                  ),
                                ),
                                StatusBadge(label: status),
                              ],
                            ),
                            if (rowContact.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                rowContact,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                            for (final err in rowErrors)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• $err',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: AppColors.error),
                                ),
                              ),
                            for (final warn in rowWarnings)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '• $warn',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(color: AppColors.warning),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
                const SizedBox(height: AppSpacing.md),
                GradientButton(
                  label: _confirming
                      ? 'Importing members...'
                      : 'Confirm & Import ($ready ready)',
                  icon: Icons.check_circle_rounded,
                  loading: _confirming,
                  expanded: true,
                  onPressed: (!_confirming && ready > 0 && token.isNotEmpty)
                      ? () async {
                          final messenger = ScaffoldMessenger.maybeOf(context);
                          final navigator = Navigator.of(context);
                          setState(() {
                            _confirming = true;
                            _errorMessage = null;
                          });
                          try {
                            final res = await widget.repository
                                .confirmMemberCsvImport(previewToken: token);
                            if (!mounted) return;
                            final importedCount =
                                _asInt(
                                  res['imported_count'] ?? res['imported'],
                                ) ??
                                ready;
                            final membershipCount =
                                _asInt(
                                  res['membership_count'] ??
                                      res['memberships_created'],
                                ) ??
                                0;
                            final skippedCount =
                                _asInt(
                                  res['skipped_count'] ?? res['skipped'],
                                ) ??
                                0;
                            final summaryParts = <String>[
                              'Imported $importedCount member${importedCount == 1 ? '' : 's'}',
                              if (membershipCount > 0)
                                '$membershipCount membership${membershipCount == 1 ? '' : 's'}',
                              if (skippedCount > 0) '$skippedCount skipped',
                            ].join(' · ');
                            navigator.pop(true);
                            messenger?.showSnackBar(
                              SnackBar(
                                content: Text('$summaryParts from CSV.'),
                              ),
                            );
                          } catch (error) {
                            if (!mounted) return;
                            setState(() {
                              _errorMessage = userFacingError(error);
                              _confirming = false;
                            });
                          }
                        }
                      : null,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
