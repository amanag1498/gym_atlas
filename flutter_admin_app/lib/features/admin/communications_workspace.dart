import 'package:gym_flutter_core/india_time.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';

class CommunicationsWorkspace extends StatefulWidget {
  const CommunicationsWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<CommunicationsWorkspace> createState() =>
      _CommunicationsWorkspaceState();
}

class _CommunicationsWorkspaceState extends State<CommunicationsWorkspace> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _inboxError;
  String _inboxSearch = '';
  final TextEditingController _inboxSearchController = TextEditingController();
  Map<String, dynamic> _connection = const {};
  List<Map<String, dynamic>> _campaigns = const [];
  List<Map<String, dynamic>> _automations = const [];
  List<Map<String, dynamic>> _notificationTypes = const [];
  List<Map<String, dynamic>> _conversations = const [];

  String get _role => widget.appUser.activeRole;

  List<Map<String, dynamic>> get _branches {
    final seen = <int>{};
    final result = <Map<String, dynamic>>[];
    final activeGymId = widget.repository.activeGymId;
    void addBranch(Map<dynamic, dynamic> raw, {Object? fallbackGymId}) {
      final map = Map<String, dynamic>.from(raw);
      map['gym_id'] ??= fallbackGymId;
      final gymId = (map['gym_id'] as num?)?.toInt();
      if (activeGymId != null && gymId != null && gymId != activeGymId) return;
      final id = (map['id'] as num?)?.toInt();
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
    return result;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _inboxSearchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _inboxError = null;
    });
    try {
      final coreFuture = Future.wait([
        widget.repository.fetchWhatsAppConnection(_role),
        widget.repository.fetchCommunicationCampaigns(_role),
        widget.repository.fetchCommunicationAutomations(_role),
        widget.repository.fetchCommunicationNotificationTypes(_role),
      ]);

      List<Map<String, dynamic>> inbox = const [];
      String? inboxErr;
      try {
        inbox = await widget.repository.fetchWhatsAppInbox(_role);
      } catch (err) {
        inboxErr = userFacingError(err);
      }

      final results = await coreFuture;
      if (!mounted) return;
      setState(() {
        _connection = results[0] as Map<String, dynamic>;
        _campaigns = results[1] as List<Map<String, dynamic>>;
        _automations = results[2] as List<Map<String, dynamic>>;
        _notificationTypes = results[3] as List<Map<String, dynamic>>;
        _conversations = inbox;
        _inboxError = inboxErr;
      });
    } catch (exception) {
      if (mounted) {
        setState(() => _error = userFacingError(exception));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _connect() async {
    await _run(() async {
      final url = await widget.repository.createWhatsAppOnboardingSession(
        _role,
      );
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('Could not open secure Meta signup.');
      }
    }, reload: false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Complete Meta signup, then return and tap Refresh.'),
      ),
    );
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool reload = true,
  }) async {
    setState(() => _busy = true);
    try {
      await action();
      if (reload) await _load();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _compose() async {
    final account = Map<String, dynamic>.from(
      _connection['account'] as Map? ?? const {},
    );
    final templates = (account['templates'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    final approvedTemplates = templates
        .where((item) => item['status'] == 'approved')
        .toList();
    final branches = _branches;

    final name = TextEditingController();
    final title = TextEditingController();
    final body = TextEditingController();
    final templateParameters = TextEditingController();
    final scheduledForController = TextEditingController();
    DateTime? scheduledFor;
    var includeInApp = true;
    int? templateId;
    String? composeError;
    var submitting = false;

    var audienceType = _role == 'platform_admin' ? 'all_members' : 'gym';
    int? selectedBranchId =
        widget.repository.activeBranchId ??
        (branches.firstOrNull?['id'] as num?)?.toInt();
    List<Map<String, dynamic>> gymMembers = const [];
    var loadingMembers = false;
    var membersLoaded = false;
    String? membersError;
    var memberSearch = '';
    final selectedMemberIds = <int>{};

    final create = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [
          name,
          title,
          body,
          templateParameters,
          scheduledForController,
        ],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            Future<void> ensureMembersLoaded() async {
              if (membersLoaded || loadingMembers) return;
              setSheetState(() {
                loadingMembers = true;
                membersError = null;
              });
              try {
                final page = await widget.repository.fetchCollection(
                  '/gym/members',
                  perPage: 100,
                  queryParameters: const {'branch_id': null},
                );
                if (!context.mounted) return;
                setSheetState(() {
                  gymMembers = page.items;
                  membersLoaded = true;
                  loadingMembers = false;
                });
              } catch (err) {
                if (!context.mounted) return;
                setSheetState(() {
                  membersError = userFacingError(err);
                  loadingMembers = false;
                });
              }
            }

            Future<void> pickScheduledFor() async {
              final now = indiaNow();
              final initial = scheduledFor != null && scheduledFor!.isAfter(now)
                  ? scheduledFor!
                  : now.add(const Duration(hours: 1));
              final date = await showDatePicker(
                currentDate: indiaToday(),
                context: context,
                initialDate: initial,
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: now.add(const Duration(days: 365)),
              );
              if (date == null || !context.mounted) return;
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(initial),
              );
              if (time == null || !context.mounted) return;
              final combined = indiaDateTime(
                date.year,
                date.month,
                date.day,
                time.hour,
                time.minute,
              );
              setSheetState(() {
                scheduledFor = combined;
                scheduledForController.text = DateFormat(
                  'dd MMM yyyy, hh:mm a',
                ).format(combined);
                composeError = null;
              });
            }

            final filteredMembers = gymMembers.where((m) {
              if (memberSearch.trim().isEmpty) return true;
              final q = memberSearch.trim().toLowerCase();
              return '${m['name'] ?? ''} ${m['email'] ?? ''} ${m['phone'] ?? ''}'
                  .toLowerCase()
                  .contains(q);
            }).toList();

            final expectedVarCount = _templateVariableCount(
              approvedTemplates,
              templateId,
            );

            return FitModalSurface(
              title: 'Create Campaign',
              subtitle:
                  'Target members with in-app announcements and approved WhatsApp templates.',
              icon: Icons.campaign_rounded,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.80,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: name,
                        decoration: const InputDecoration(
                          labelText: 'Campaign name *',
                        ),
                        onChanged: (_) {
                          if (composeError != null) {
                            setSheetState(() => composeError = null);
                          }
                        },
                      ),
                      if (_role != 'platform_admin') ...[
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<String>(
                          initialValue: audienceType,
                          decoration: const InputDecoration(
                            labelText: 'Audience',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'gym',
                              child: Text('All gym members'),
                            ),
                            DropdownMenuItem(
                              value: 'branch',
                              child: Text('Specific branch'),
                            ),
                            DropdownMenuItem(
                              value: 'selected_members',
                              child: Text('Selected members'),
                            ),
                          ],
                          onChanged: (value) {
                            final next = value ?? 'gym';
                            setSheetState(() {
                              audienceType = next;
                              composeError = null;
                            });
                            if (next == 'selected_members') {
                              ensureMembersLoaded();
                            }
                          },
                        ),
                        if (audienceType == 'branch') ...[
                          const SizedBox(height: AppSpacing.sm),
                          DropdownButtonFormField<int>(
                            initialValue:
                                branches.any(
                                  (b) =>
                                      (b['id'] as num?)?.toInt() ==
                                      selectedBranchId,
                                )
                                ? selectedBranchId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Target branch *',
                            ),
                            items: branches
                                .map(
                                  (branch) => DropdownMenuItem<int>(
                                    value: (branch['id'] as num).toInt(),
                                    child: Text(
                                      branch['name']?.toString() ?? 'Branch',
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) => setSheetState(() {
                              selectedBranchId = value;
                              composeError = null;
                            }),
                          ),
                        ],
                        if (audienceType == 'selected_members') ...[
                          const SizedBox(height: AppSpacing.sm),
                          Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Selected members (${selectedMemberIds.length}) *',
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              if (selectedMemberIds.isNotEmpty)
                                TextButton(
                                  onPressed: () =>
                                      setSheetState(selectedMemberIds.clear),
                                  child: const Text('Clear'),
                                ),
                            ],
                          ),
                          TextField(
                            decoration: const InputDecoration(
                              labelText: 'Search members',
                              prefixIcon: Icon(Icons.search_rounded),
                              isDense: true,
                            ),
                            onChanged: (value) =>
                                setSheetState(() => memberSearch = value),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          if (loadingMembers)
                            const LinearProgressIndicator(minHeight: 2)
                          else if (membersError != null)
                            ErrorState(
                              message: membersError!,
                              onRetry: ensureMembersLoaded,
                            )
                          else
                            Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(maxHeight: 160),
                              padding: const EdgeInsets.all(AppSpacing.xs),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSoft,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: AppColors.stroke),
                              ),
                              child: filteredMembers.isEmpty
                                  ? Text(
                                      'No matching members found.',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    )
                                  : SingleChildScrollView(
                                      child: Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: filteredMembers
                                            .map((member) {
                                              final id =
                                                  (member['id'] as num?)
                                                      ?.toInt();
                                              if (id == null) return null;
                                              return FilterChip(
                                                label: Text(
                                                  member['name']?.toString() ??
                                                      'Member #$id',
                                                ),
                                                selected: selectedMemberIds
                                                    .contains(id),
                                                onSelected: (selected) =>
                                                    setSheetState(() {
                                                      if (selected) {
                                                        selectedMemberIds.add(
                                                          id,
                                                        );
                                                      } else {
                                                        selectedMemberIds
                                                            .remove(id);
                                                      }
                                                      composeError = null;
                                                    }),
                                              );
                                            })
                                            .whereType<Widget>()
                                            .toList(),
                                      ),
                                    ),
                            ),
                        ],
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: scheduledForController,
                        readOnly: true,
                        onTap: pickScheduledFor,
                        decoration: InputDecoration(
                          labelText: 'Schedule for (optional)',
                          hintText: 'Leave empty to save as unscheduled draft',
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (scheduledFor != null)
                                IconButton(
                                  tooltip: 'Clear schedule',
                                  icon: const Icon(
                                    Icons.clear_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () => setSheetState(() {
                                    scheduledFor = null;
                                    scheduledForController.clear();
                                    composeError = null;
                                  }),
                                ),
                              IconButton(
                                tooltip: 'Pick schedule date & time',
                                icon: const Icon(Icons.schedule_rounded),
                                onPressed: pickScheduledFor,
                              ),
                            ],
                          ),
                        ),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('In-app notification'),
                        value: includeInApp,
                        onChanged: (value) => setSheetState(() {
                          includeInApp = value ?? true;
                          composeError = null;
                        }),
                      ),
                      if (includeInApp) ...[
                        TextField(
                          controller: title,
                          decoration: const InputDecoration(
                            labelText: 'Notification title *',
                          ),
                          onChanged: (_) {
                            if (composeError != null) {
                              setSheetState(() => composeError = null);
                            }
                          },
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        TextField(
                          controller: body,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Message *',
                          ),
                          onChanged: (_) {
                            if (composeError != null) {
                              setSheetState(() => composeError = null);
                            }
                          },
                        ),
                      ],
                      if (approvedTemplates.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<int?>(
                          initialValue: templateId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'WhatsApp template (optional)',
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('No WhatsApp message'),
                            ),
                            ...approvedTemplates.map(
                              (item) => DropdownMenuItem<int?>(
                                value: (item['id'] as num).toInt(),
                                child: Text(
                                  '${item['name']} (${item['language']})',
                                ),
                              ),
                            ),
                          ],
                          onChanged: (value) => setSheetState(() {
                            templateId = value;
                            templateParameters.clear();
                            composeError = null;
                          }),
                        ),
                      ],
                      if (expectedVarCount > 0) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: templateParameters,
                          minLines: 2,
                          maxLines: 5,
                          decoration: InputDecoration(
                            labelText:
                                '$expectedVarCount WhatsApp value(s), one per line *',
                            hintText:
                                '{member_name}\nYour membership expires soon',
                          ),
                          onChanged: (_) {
                            if (composeError != null) {
                              setSheetState(() => composeError = null);
                            }
                          },
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Available fields: {member_name}, {notification_title}, {notification_message}, {gym_name}, {branch_name}. Static text is also allowed.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                      if (composeError != null) ...[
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
                            composeError!,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppColors.error),
                          ),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      GradientButton(
                        label: submitting
                            ? 'Creating Campaign...'
                            : 'Create Draft Campaign',
                        icon: Icons.check_rounded,
                        loading: submitting,
                        expanded: true,
                        onPressed: submitting
                            ? null
                            : () async {
                                final parsedParams = templateParameters.text
                                    .split(RegExp(r'\r?\n'))
                                    .map((value) => value.trim())
                                    .where((value) => value.isNotEmpty)
                                    .toList();
                                String? err;
                                if (name.text.trim().isEmpty) {
                                  err = 'Enter a campaign name.';
                                } else if (!includeInApp &&
                                    templateId == null) {
                                  err =
                                      'Enable at least one delivery channel.';
                                } else if (includeInApp &&
                                    title.text.trim().isEmpty) {
                                  err = 'Enter an in-app notification title.';
                                } else if (includeInApp &&
                                    body.text.trim().isEmpty) {
                                  err = 'Enter an in-app notification message.';
                                } else if (_role != 'platform_admin' &&
                                    audienceType == 'branch' &&
                                    selectedBranchId == null) {
                                  err = 'Select a target branch.';
                                } else if (_role != 'platform_admin' &&
                                    audienceType == 'selected_members' &&
                                    selectedMemberIds.isEmpty) {
                                  err = 'Select at least one member.';
                                } else if (templateId != null &&
                                    parsedParams.length != expectedVarCount) {
                                  err =
                                      'Provide exactly $expectedVarCount WhatsApp parameter value(s) (currently ${parsedParams.length}).';
                                } else if (scheduledFor != null &&
                                    scheduledFor!.isBefore(
                                      indiaNow().subtract(
                                        const Duration(minutes: 1),
                                      ),
                                    )) {
                                  err = 'Scheduled time must be in the future.';
                                }

                                if (err != null) {
                                  setSheetState(() => composeError = err);
                                  return;
                                }

                                setSheetState(() {
                                  submitting = true;
                                  composeError = null;
                                });
                                try {
                                  await widget.repository
                                      .createCommunicationCampaign(_role, {
                                        'name': name.text.trim(),
                                        'audience_type':
                                            _role == 'platform_admin'
                                            ? 'all_members'
                                            : audienceType,
                                        if (_role != 'platform_admin')
                                          'branch_id': audienceType == 'branch'
                                              ? selectedBranchId
                                              : null,
                                        if (_role != 'platform_admin' &&
                                            audienceType == 'selected_members')
                                          'member_ids': selectedMemberIds
                                              .toList(),
                                        if (scheduledFor != null)
                                          'scheduled_for': scheduledFor!
                                              .toUtc()
                                              .toIso8601String(),
                                        'channels': {
                                          if (includeInApp)
                                            'in_app': {
                                              'notification_type':
                                                  'manual_campaign',
                                              'title': title.text.trim(),
                                              'body': body.text.trim(),
                                            },
                                          if (templateId != null)
                                            'whatsapp': {
                                              'whatsapp_template_id':
                                                  templateId,
                                              'template_parameters':
                                                  parsedParams,
                                            },
                                        },
                                      });
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext, true);
                                  }
                                } catch (exception) {
                                  if (context.mounted) {
                                    setSheetState(() {
                                      composeError = userFacingError(exception);
                                      submitting = false;
                                    });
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
        ),
      ),
    );
    if (create != true) return;
    await _load();
  }

  Future<void> _sendCampaign(Map<String, dynamic> campaign) async {
    try {
      final id = (campaign['id'] as num).toInt();
      final preview = await widget.repository.previewCommunicationCampaign(
        _role,
        id,
      );
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => ConfirmationDialog(
          title: 'Confirm campaign send',
          message:
              '${preview['eligible'] ?? 0} delivery target(s) are eligible and '
              '${preview['excluded'] ?? 0} will be excluded by consent, sender, or template checks. Continue?',
          confirmLabel: 'Send now',
        ),
      );
      if (confirmed == true) {
        await _run(
          () => widget.repository.sendCommunicationCampaign(_role, id),
        );
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(exception))));
      }
    }
  }

  Future<void> _cancelCampaign(Map<String, dynamic> campaign) async {
    final id = (campaign['id'] as num?)?.toInt();
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Cancel campaign?',
        message:
            'This draft or scheduled campaign will be cancelled and will not be sent.',
        confirmLabel: 'Cancel campaign',
      ),
    );
    if (confirmed != true) return;
    await _run(() => widget.repository.cancelCommunicationCampaign(_role, id));
  }

  Future<void> _editAutomation([Map<String, dynamic>? existing]) async {
    final account = Map<String, dynamic>.from(
      _connection['account'] as Map? ?? const {},
    );
    final templates = (account['templates'] as List? ?? const [])
        .whereType<Map>()
        .where(
          (item) =>
              item['status'] == 'approved' &&
              item['category']?.toString().toLowerCase() == 'utility',
        )
        .toList();
    var type =
        existing?['notification_type']?.toString() ??
        (_notificationTypes.isEmpty
            ? 'membership_expiry'
            : _notificationTypes.first['value'].toString());
    var inApp = existing?['in_app_enabled'] != false;
    var isEnabled = existing?['is_enabled'] != false;
    var whatsApp =
        existing?['whatsapp_enabled'] == true ||
        (existing == null && templates.isNotEmpty);
    final existingTemplateId = (existing?['whatsapp_template_id'] as num?)
        ?.toInt();
    int? templateId =
        templates.any(
          (item) => (item['id'] as num?)?.toInt() == existingTemplateId,
        )
        ? existingTemplateId
        : (templates.isEmpty ? null : (templates.first['id'] as num).toInt());
    if (templateId == null) whatsApp = false;
    final existingConfiguration = Map<String, dynamic>.from(
      existing?['configuration'] as Map? ?? const {},
    );
    final parameterValues = TextEditingController(
      text:
          (existingConfiguration['template_parameter_values'] as List? ??
                  const [])
              .join('\n'),
    );
    String? formError;
    var saving = false;
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [parameterValues],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final expectedCount = _templateVariableCount(templates, templateId);
            return FitModalSurface(
              title: 'Lifecycle Automation',
              subtitle:
                  'Configure automated in-app and WhatsApp utility triggers.',
              icon: Icons.auto_awesome_rounded,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: _notificationTypes.any(
                            (item) => item['value']?.toString() == type,
                          )
                          ? type
                          : null,
                      decoration: const InputDecoration(labelText: 'Trigger'),
                      items: _notificationTypes
                          .map(
                            (item) => DropdownMenuItem<String>(
                              value: item['value']?.toString(),
                              child: Text(item['label']?.toString() ?? ''),
                            ),
                          )
                          .toList(),
                      onChanged: (value) => setSheetState(() {
                        type = value ?? type;
                        formError = null;
                      }),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Rule active'),
                      subtitle: const Text('Pause without deleting its setup.'),
                      value: isEnabled,
                      onChanged: (value) => setSheetState(() {
                        isEnabled = value;
                        formError = null;
                      }),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('In-app notification'),
                      value: inApp,
                      onChanged: (value) => setSheetState(() {
                        inApp = value;
                        formError = null;
                      }),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('WhatsApp utility template'),
                      value: whatsApp,
                      onChanged: (value) {
                        if (value && templates.isEmpty) {
                          setSheetState(
                            () => formError =
                                'No approved WhatsApp utility templates are synced yet.',
                          );
                          return;
                        }
                        setSheetState(() {
                          whatsApp = value;
                          formError = null;
                        });
                      },
                    ),
                    if (whatsApp)
                      DropdownButtonFormField<int>(
                        initialValue: templateId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Template',
                        ),
                        items: templates
                            .map(
                              (item) => DropdownMenuItem<int>(
                                value: (item['id'] as num).toInt(),
                                child: Text(
                                  '${item['name']} (${item['language']})',
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setSheetState(() {
                          templateId = value;
                          parameterValues.clear();
                          formError = null;
                        }),
                      ),
                    if (whatsApp && expectedCount > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: parameterValues,
                        minLines: 2,
                        maxLines: 5,
                        decoration: InputDecoration(
                          labelText:
                              '$expectedCount variable value(s), one per line *',
                          hintText: '{member_name}\n{notification_message}',
                        ),
                        onChanged: (_) {
                          if (formError != null) {
                            setSheetState(() => formError = null);
                          }
                        },
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Available fields: {member_name}, {notification_title}, {notification_message}, {gym_name}, {branch_name}. Static text is also allowed.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                    if (formError != null) ...[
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
                          formError!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.error),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.md),
                    GradientButton(
                      label: saving
                          ? 'Saving...'
                          : (existing == null ? 'Enable Rule' : 'Save Rule'),
                      icon: Icons.check_rounded,
                      loading: saving,
                      expanded: true,
                      onPressed: saving
                          ? null
                          : () async {
                              final parsedParams = parameterValues.text
                                  .split(RegExp(r'\r?\n'))
                                  .map((value) => value.trim())
                                  .where((value) => value.isNotEmpty)
                                  .toList();
                              if (!inApp && !whatsApp) {
                                setSheetState(
                                  () => formError =
                                      'Enable at least one delivery channel (In-app or WhatsApp).',
                                );
                                return;
                              }
                              if (whatsApp && templateId == null) {
                                setSheetState(
                                  () => formError =
                                      'Select an approved WhatsApp utility template.',
                                );
                                return;
                              }
                              if (whatsApp &&
                                  parsedParams.length != expectedCount) {
                                setSheetState(
                                  () => formError =
                                      'Provide exactly $expectedCount variable value(s) (currently ${parsedParams.length}).',
                                );
                                return;
                              }

                              setSheetState(() {
                                saving = true;
                                formError = null;
                              });
                              try {
                                await widget.repository
                                    .saveCommunicationAutomation(_role, {
                                      'notification_type': type,
                                      'recipient_role': 'member',
                                      if (_role != 'platform_admin')
                                        'branch_id': existing?['branch_id'],
                                      'in_app_enabled': inApp,
                                      'whatsapp_enabled': whatsApp,
                                      'whatsapp_template_id': whatsApp
                                          ? templateId
                                          : null,
                                      'is_enabled': isEnabled,
                                      'configuration': <String, dynamic>{
                                        if (whatsApp)
                                          'template_parameter_values':
                                              parsedParams,
                                      },
                                    });
                                if (sheetContext.mounted) {
                                  Navigator.pop(sheetContext, true);
                                }
                              } catch (err) {
                                if (context.mounted) {
                                  setSheetState(() {
                                    formError = userFacingError(err);
                                    saving = false;
                                  });
                                }
                              }
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    if (save != true) return;
    await _load();
  }

  int _templateVariableCount(
    List<Map<dynamic, dynamic>> templates,
    int? templateId,
  ) {
    final selected = templates.where(
      (item) => (item['id'] as num?)?.toInt() == templateId,
    );
    if (selected.isEmpty) return 0;
    final components = (selected.first['components'] as List? ?? const [])
        .whereType<Map>();
    final bodies = components.where(
      (item) => item['type']?.toString().toUpperCase() == 'BODY',
    );
    if (bodies.isEmpty) return 0;
    final matches = RegExp(
      r'\{\{(\d+)\}\}',
    ).allMatches(bodies.first['text']?.toString() ?? '');
    return matches.map((match) => match.group(1)).toSet().length;
  }

  Future<void> _editTemplate([Map<String, dynamic>? existing]) async {
    final name = TextEditingController(text: existing?['name']?.toString());
    final language = TextEditingController(
      text: existing?['language']?.toString() ?? 'en_US',
    );
    final components = (existing?['components'] as List? ?? const [])
        .whereType<Map>();
    final bodyComponent = components.where(
      (item) => item['type']?.toString().toUpperCase() == 'BODY',
    );
    final body = TextEditingController(
      text: bodyComponent.isEmpty
          ? ''
          : bodyComponent.first['text']?.toString() ?? '',
    );
    final samples = TextEditingController();
    var category = existing?['category']?.toString().toLowerCase() ?? 'utility';
    String? formError;
    var saving = false;
    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [name, language, body, samples],
        child: StatefulBuilder(
          builder: (context, setSheetState) => FitModalSurface(
            title: existing == null ? 'Create Meta Template' : 'Edit Template',
            subtitle:
                'Meta reviews every template before it becomes available for sending.',
            icon: Icons.description_outlined,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: name,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'Template name (lowercase_with_underscores) *',
                    ),
                    onChanged: (_) {
                      if (formError != null) {
                        setSheetState(() => formError = null);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    controller: language,
                    enabled: existing == null,
                    decoration: const InputDecoration(labelText: 'Language *'),
                    onChanged: (_) {
                      if (formError != null) {
                        setSheetState(() => formError = null);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  DropdownButtonFormField<String>(
                    initialValue: category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: const [
                      DropdownMenuItem(
                        value: 'utility',
                        child: Text('Utility'),
                      ),
                      DropdownMenuItem(
                        value: 'marketing',
                        child: Text('Marketing'),
                      ),
                    ],
                    onChanged: (value) => setSheetState(() {
                      category = value ?? category;
                      formError = null;
                    }),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    controller: body,
                    maxLines: 5,
                    decoration: const InputDecoration(
                      labelText: 'Message body *',
                      hintText: 'Hi {{1}}, your membership expires on {{2}}.',
                    ),
                    onChanged: (_) {
                      if (formError != null) {
                        setSheetState(() => formError = null);
                      }
                    },
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  TextField(
                    controller: samples,
                    decoration: const InputDecoration(
                      labelText: 'Sample values, comma separated',
                      hintText: 'Aman, 31 August',
                    ),
                  ),
                  if (formError != null) ...[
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
                        formError!,
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall?.copyWith(color: AppColors.error),
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  GradientButton(
                    label: saving ? 'Submitting...' : 'Submit to Meta',
                    icon: Icons.send_rounded,
                    loading: saving,
                    expanded: true,
                    onPressed: saving
                        ? null
                        : () async {
                            final trimmedName = name.text.trim().toLowerCase();
                            if (existing == null) {
                              if (trimmedName.isEmpty ||
                                  !RegExp(
                                    r'^[a-z0-9_]+$',
                                  ).hasMatch(trimmedName)) {
                                setSheetState(
                                  () => formError =
                                      'Template name must contain only lowercase letters, numbers, and underscores.',
                                );
                                return;
                              }
                              if (language.text.trim().isEmpty) {
                                setSheetState(
                                  () => formError = 'Enter a language code.',
                                );
                                return;
                              }
                            }
                            if (body.text.trim().isEmpty) {
                              setSheetState(
                                () =>
                                    formError = 'Enter a template message body.',
                              );
                              return;
                            }

                            setSheetState(() {
                              saving = true;
                              formError = null;
                            });
                            final payload = <String, dynamic>{
                              if (existing == null) 'name': trimmedName,
                              if (existing == null)
                                'language': language.text.trim(),
                              'category': category,
                              'body': body.text.trim(),
                              'sample_values': samples.text
                                  .split(',')
                                  .map((value) => value.trim())
                                  .where((value) => value.isNotEmpty)
                                  .toList(),
                            };
                            try {
                              if (existing == null) {
                                await widget.repository.createWhatsAppTemplate(
                                  _role,
                                  payload,
                                );
                              } else {
                                await widget.repository.updateWhatsAppTemplate(
                                  _role,
                                  (existing['id'] as num).toInt(),
                                  payload,
                                );
                              }
                              if (sheetContext.mounted) {
                                Navigator.pop(sheetContext, true);
                              }
                            } catch (err) {
                              if (context.mounted) {
                                setSheetState(() {
                                  formError = userFacingError(err);
                                  saving = false;
                                });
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
    );
    if (save != true) return;
    await _load();
  }

  Future<void> _openConversation(Map<String, dynamic> conversation) async {
    final id = (conversation['id'] as num).toInt();
    Map<String, dynamic> detail;
    try {
      detail = await widget.repository.fetchWhatsAppConversation(_role, id);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
      return;
    }
    if (!mounted) return;
    final convMap = Map<String, dynamic>.from(
      detail['conversation'] as Map? ?? conversation,
    );
    final rawExpiresAt =
        convMap['service_window_expires_at'] ??
        conversation['service_window_expires_at'];
    final expiresAt = rawExpiresAt != null
        ? tryParseIndiaDate(rawExpiresAt.toString())
        : null;
    final windowOpen =
        expiresAt != null && expiresAt.toUtc().isAfter(DateTime.now().toUtc());

    final envelope = Map<String, dynamic>.from(
      detail['messages'] as Map? ?? const {},
    );
    final messages =
        ((envelope['data'] ?? detail['messages']) as List? ?? const [])
            .whereType<Map>()
            .toList();
    final account = Map<String, dynamic>.from(
      _connection['account'] as Map? ?? const {},
    );
    final templates = (account['templates'] as List? ?? const [])
        .whereType<Map>()
        .where((item) => item['status'] == 'approved')
        .toList();
    final controller = TextEditingController();
    final templateParametersController = TextEditingController();
    int? templateId = !windowOpen && templates.isNotEmpty
        ? (templates.first['id'] as num?)?.toInt()
        : null;
    String? replyError;
    var sending = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [controller, templateParametersController],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final paramCount = _templateVariableCount(templates, templateId);
            return FitModalSurface(
              title:
                  convMap['contact_name']?.toString() ??
                  convMap['contact_wa_id']?.toString() ??
                  'Conversation',
              subtitle:
                  '${convMap['contact_wa_id'] ?? ''} · ${convMap['status'] ?? 'open'}',
              icon: Icons.chat_bubble_outline_rounded,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.80,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 260),
                        child: messages.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(AppSpacing.md),
                                child: Text('No messages in this thread yet.'),
                              )
                            : ListView(
                                shrinkWrap: true,
                                children: messages.reversed
                                    .map(
                                      (message) => ListTile(
                                        dense: true,
                                        contentPadding: EdgeInsets.zero,
                                        title: Text(
                                          message['body']?.toString() ??
                                              'Template message',
                                        ),
                                        subtitle: Text(
                                          [
                                            message['direction']?.toString() ??
                                                '',
                                            prettyDateTime(
                                              message['created_at'] ??
                                                  message['sent_at'],
                                            ),
                                          ]
                                              .where((s) => s.isNotEmpty)
                                              .join(' · '),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      if (!windowOpen) ...[
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            templates.isNotEmpty
                                ? 'The 24-hour customer service window has expired. Free-form replies are closed — select an approved WhatsApp template below to message this contact.'
                                : 'The 24-hour customer service window has expired and no approved WhatsApp templates are available. Sync or create an approved template first.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                      if (windowOpen && templateId == null)
                        TextField(
                          controller: controller,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText:
                                'Reply inside the 24-hour service window',
                          ),
                          onChanged: (_) {
                            if (replyError != null) {
                              setSheetState(() => replyError = null);
                            }
                          },
                        ),
                      if (templates.isNotEmpty) ...[
                        if (windowOpen) const SizedBox(height: AppSpacing.sm),
                        DropdownButtonFormField<int?>(
                          initialValue: templateId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: windowOpen
                                ? 'Or use an approved template'
                                : 'Approved WhatsApp template *',
                          ),
                          items: [
                            if (windowOpen)
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Free-form reply'),
                              ),
                            ...templates.map(
                              (item) => DropdownMenuItem<int?>(
                                value: (item['id'] as num).toInt(),
                                child: Text(
                                  '${item['name']} (${item['language']})',
                                ),
                              ),
                            ),
                          ],
                          onChanged: (value) => setSheetState(() {
                            templateId = value;
                            templateParametersController.clear();
                            replyError = null;
                          }),
                        ),
                      ],
                      if (templateId != null && paramCount > 0) ...[
                        const SizedBox(height: AppSpacing.sm),
                        TextField(
                          controller: templateParametersController,
                          minLines: 2,
                          maxLines: 5,
                          decoration: InputDecoration(
                            labelText:
                                '$paramCount template parameter(s), one per line *',
                            hintText:
                                'Enter each {{variable}} value on its own line',
                          ),
                          onChanged: (_) {
                            if (replyError != null) {
                              setSheetState(() => replyError = null);
                            }
                          },
                        ),
                      ],
                      if (replyError != null) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          replyError!,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppColors.error),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      GradientButton(
                        label: sending ? 'Sending...' : 'Send Reply',
                        icon: Icons.send_rounded,
                        loading: sending,
                        expanded: true,
                        onPressed:
                            sending || (!windowOpen && templates.isEmpty)
                            ? null
                            : () async {
                                final parsedParams =
                                    templateParametersController.text
                                        .split(RegExp(r'\r?\n'))
                                        .map((line) => line.trim())
                                        .where((line) => line.isNotEmpty)
                                        .toList();
                                if (!windowOpen && templateId == null) {
                                  setSheetState(
                                    () => replyError =
                                        'Select an approved WhatsApp template to reply outside the 24-hour service window.',
                                  );
                                  return;
                                }
                                if (templateId == null &&
                                    controller.text.trim().isEmpty) {
                                  setSheetState(
                                    () =>
                                        replyError = 'Enter a reply message.',
                                  );
                                  return;
                                }
                                if (templateId != null &&
                                    parsedParams.length != paramCount) {
                                  setSheetState(
                                    () => replyError =
                                        'Provide exactly $paramCount template parameter value(s) (currently ${parsedParams.length}).',
                                  );
                                  return;
                                }
                                setSheetState(() {
                                  sending = true;
                                  replyError = null;
                                });
                                try {
                                  await widget.repository
                                      .replyToWhatsAppConversation(
                                        _role,
                                        id,
                                        body: templateId == null
                                            ? controller.text
                                            : null,
                                        templateId: templateId,
                                        templateParameters: templateId != null
                                            ? parsedParams
                                            : null,
                                      );
                                  if (sheetContext.mounted) {
                                    Navigator.pop(sheetContext);
                                  }
                                  await _load();
                                } catch (error) {
                                  if (context.mounted) {
                                    setSheetState(() {
                                      replyError = userFacingError(error);
                                      sending = false;
                                    });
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
        ),
      ),
    );
  }

  Future<void> _confirmDisconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Disconnect WhatsApp Business?',
        message:
            'Automated WhatsApp notifications, campaign template sends, and inbox replies will pause until reconnected.',
        confirmLabel: 'Disconnect',
      ),
    );
    if (confirmed != true) return;
    await _run(() => widget.repository.disconnectWhatsApp(_role));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const LoadingState(label: 'Loading communications...');
    }
    if (_error != null) return ErrorState(message: _error!, onRetry: _load);
    final account = Map<String, dynamic>.from(
      _connection['account'] as Map? ?? const {},
    );
    final connected = account['status'] == 'connected';
    final phones = (account['phone_numbers'] as List? ?? const []).length;
    final templates = (account['templates'] as List? ?? const []).length;

    final filteredConversations = _conversations.where((conversation) {
      final query = _inboxSearch.trim().toLowerCase();
      if (query.isEmpty) return true;
      final haystack = [
        conversation['contact_name'],
        conversation['contact_wa_id'],
        conversation['member_name'],
        conversation['last_message_preview'],
        conversation['status'],
      ].map((v) => v?.toString() ?? '').join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          PremiumCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.chat_rounded,
                      color: connected ? AppColors.success : AppColors.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        connected
                            ? 'WhatsApp connected'
                            : 'Connect WhatsApp Business',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    StatusBadge(
                      label: connected ? 'Active' : 'Disconnected',
                      color: connected ? AppColors.success : AppColors.warning,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  connected
                      ? '${account['business_name'] ?? 'Business account'} · $phones number(s) · $templates template(s)'
                      : 'Use secure Meta Embedded Signup. Atlas never asks you to paste an API token.',
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    GradientButton(
                      label: connected ? 'Sync templates' : 'Connect with Meta',
                      icon: connected ? Icons.sync_rounded : Icons.link_rounded,
                      onPressed: _busy
                          ? null
                          : connected
                          ? () => _run(
                              () => widget.repository.syncWhatsAppTemplates(
                                _role,
                              ),
                            )
                          : _connect,
                    ),
                    if (connected)
                      OutlinedButton(
                        onPressed: _busy ? null : _confirmDisconnect,
                        child: const Text('Disconnect'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Message templates',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton.icon(
                onPressed: connected && !_busy ? () => _editTemplate() : null,
                icon: const Icon(Icons.add),
                label: const Text('New template'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if ((account['templates'] as List? ?? const []).isEmpty)
            const PremiumCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('No templates synced'),
                subtitle: Text(
                  'Create a template or sync approved templates from Meta.',
                ),
              ),
            )
          else
            ...(account['templates'] as List).whereType<Map>().map(
              (template) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: PremiumCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(template['name']?.toString() ?? 'Template'),
                    subtitle: Text(
                      '${template['category'] ?? 'utility'} · ${template['language'] ?? ''} · ${template['status'] ?? 'pending'}',
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StatusBadge(
                          label: template['status']?.toString() ?? 'pending',
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit_outlined),
                      ],
                    ),
                    onTap: _busy
                        ? null
                        : () => _editTemplate(
                            Map<String, dynamic>.from(template),
                          ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Campaigns',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              GradientButton(
                label: 'New',
                icon: Icons.add_rounded,
                onPressed: _busy ? null : _compose,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_campaigns.isEmpty)
            const PremiumCard(
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('No campaigns yet'),
                subtitle: Text('Create a draft, review it, then send it.'),
              ),
            )
          else
            ..._campaigns.map((campaign) {
              final status =
                  (campaign['status']?.toString() ?? 'draft').toLowerCase();
              final canCancel = status == 'draft' || status == 'scheduled';
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: PremiumCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  campaign['name']?.toString() ?? 'Campaign',
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    status,
                                    if (campaign['audience_type'] != null)
                                      campaign['audience_type']
                                          .toString()
                                          .replaceAll('_', ' '),
                                    '${campaign['recipients_count'] ?? 0} deliveries',
                                    if (campaign['scheduled_for'] != null)
                                      'Scheduled ${prettyDateTime(campaign['scheduled_for'])}',
                                  ].join(' · '),
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          StatusBadge(label: status),
                        ],
                      ),
                      if (status == 'draft' || canCancel) ...[
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (status == 'draft')
                              FilledButton(
                                onPressed: _busy
                                    ? null
                                    : () => _sendCampaign(campaign),
                                child: const Text('Send now'),
                              ),
                            if (canCancel)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _cancelCampaign(campaign),
                                child: const Text(
                                  'Cancel campaign',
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
            }),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Automations',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              TextButton.icon(
                onPressed: _busy ? null : () => _editAutomation(),
                icon: const Icon(Icons.add),
                label: const Text('Add rule'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          PremiumCard(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(
                Icons.auto_awesome_rounded,
                color: AppColors.primary,
              ),
              title: Text(
                '${_automations.where((item) => item['is_enabled'] == true).length} active rules',
              ),
              subtitle: const Text(
                'Lifecycle rules are kept separate from manual campaigns and respect member consent.',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          ..._automations.map(
            (automation) => Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: PremiumCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    automation['notification_type']?.toString().replaceAll(
                          '_',
                          ' ',
                        ) ??
                        'Notification rule',
                  ),
                  subtitle: Text(
                    [
                      if (automation['in_app_enabled'] == true) 'In-app',
                      if (automation['whatsapp_enabled'] == true) 'WhatsApp',
                    ].join(' + '),
                  ),
                  trailing: Switch.adaptive(
                    value: automation['is_enabled'] == true,
                    onChanged: null,
                  ),
                  onTap: _busy
                      ? null
                      : () => _editAutomation(
                          Map<String, dynamic>.from(automation),
                        ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: Text(
                  'WhatsApp inbox (${filteredConversations.length})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Refresh inbox',
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _inboxSearchController,
            decoration: InputDecoration(
              labelText: 'Search WhatsApp conversations',
              prefixIcon: const Icon(Icons.search_rounded),
              isDense: true,
              suffixIcon: _inboxSearch.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        _inboxSearchController.clear();
                        setState(() => _inboxSearch = '');
                      },
                      icon: const Icon(Icons.clear_rounded),
                    )
                  : null,
            ),
            onChanged: (value) => setState(() => _inboxSearch = value),
          ),
          const SizedBox(height: 8),
          if (_inboxError != null)
            ErrorState(message: _inboxError!, onRetry: _load)
          else if (filteredConversations.isEmpty)
            EmptyState(
              title: _conversations.isEmpty
                  ? 'No conversations yet'
                  : 'No matching conversations',
              message: _conversations.isEmpty
                  ? 'Member replies will appear here after webhook delivery.'
                  : 'Try clearing or adjusting your search query.',
              icon: Icons.mark_chat_unread_outlined,
            )
          else
            ...filteredConversations.map(
              (conversation) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: PremiumCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      child: Icon(Icons.person_outline_rounded),
                    ),
                    title: Text(
                      conversation['contact_name']?.toString() ??
                          conversation['contact_wa_id']?.toString() ??
                          'WhatsApp contact',
                    ),
                    subtitle: Text(
                      '${conversation['messages_count'] ?? 0} message(s) · ${conversation['status'] ?? 'open'}',
                    ),
                    trailing: StatusBadge(
                      label: conversation['status']?.toString() ?? 'open',
                    ),
                    onTap: () => _openConversation(conversation),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
