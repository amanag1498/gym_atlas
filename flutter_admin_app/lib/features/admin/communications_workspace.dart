import 'package:flutter/material.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';
import 'package:gym_flutter_core/india_time.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

enum _CommTab { campaigns, inbox, automations, whatsapp }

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
  final TextEditingController _inboxSearchController = TextEditingController();

  _CommTab _tab = _CommTab.campaigns;
  String? _campaignStatusFilter;
  String _inboxSearch = '';
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _inboxError;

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

  Map<String, dynamic> get _account =>
      Map<String, dynamic>.from(_connection['account'] as Map? ?? const {});

  bool get _connected => _account['status'] == 'connected';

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

  Future<void> _compose() async {
    final templates = (_account['templates'] as List? ?? const [])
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
    final selectedMemberIds = <int>{};

    final create = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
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
              final initial =
                  scheduledFor != null && scheduledFor!.isAfter(now)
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

            final selectedMembers = gymMembers
                .where(
                  (m) => selectedMemberIds.contains((m['id'] as num?)?.toInt()),
                )
                .toList();
            final expectedVarCount = _templateVariableCount(
              approvedTemplates,
              templateId,
            );

            return MemberTaskSheet(
              title: 'Create campaign',
              busy: submitting,
              sections: [
                MemberSheetPanel(
                  title: 'Campaign & audience',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextField(
                        controller: name,
                        decoration: const InputDecoration(
                          labelText: 'Campaign name *',
                          hintText: 'e.g. Weekend bootcamp invite',
                        ),
                        onChanged: (_) {
                          if (composeError != null) {
                            setSheetState(() => composeError = null);
                          }
                        },
                      ),
                      if (_role != 'platform_admin') ...[
                        DropdownButtonFormField<String>(
                          initialValue: audienceType,
                          isExpanded: true,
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
                          onChanged: submitting
                              ? null
                              : (value) {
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
                        if (audienceType == 'branch')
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
                            onChanged: submitting
                                ? null
                                : (value) => setSheetState(() {
                                    selectedBranchId = value;
                                    composeError = null;
                                  }),
                          ),
                        if (audienceType == 'selected_members') ...[
                          if (loadingMembers)
                            const LinearProgressIndicator(minHeight: 2)
                          else if (membersError != null)
                            ErrorState(
                              message: membersError!,
                              onRetry: ensureMembersLoaded,
                            )
                          else
                            AttendanceMultiMemberField(
                              selectedMembers: selectedMembers,
                              onTap: submitting
                                  ? null
                                  : () async {
                                      final picked =
                                          await showAttendanceMultiMemberPicker(
                                            context,
                                            members: gymMembers,
                                            selectedIds: selectedMemberIds,
                                          );
                                      if (!context.mounted || picked == null) {
                                        return;
                                      }
                                      setSheetState(() {
                                        selectedMemberIds
                                          ..clear()
                                          ..addAll(picked);
                                        composeError = null;
                                      });
                                    },
                            ),
                        ],
                      ],
                      TextField(
                        controller: scheduledForController,
                        readOnly: true,
                        onTap: submitting ? null : pickScheduledFor,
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
                                onPressed: submitting ? null : pickScheduledFor,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Channels & content',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('In-app notification'),
                          subtitle: const Text(
                            'Deliver directly to members inside Gym Atlas.',
                          ),
                          value: includeInApp,
                          onChanged: submitting
                              ? null
                              : (value) => setSheetState(() {
                                  includeInApp = value;
                                  composeError = null;
                                }),
                        ),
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
                      if (approvedTemplates.isNotEmpty)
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
                          onChanged: submitting
                              ? null
                              : (value) => setSheetState(() {
                                  templateId = value;
                                  templateParameters.clear();
                                  composeError = null;
                                }),
                        ),
                      if (expectedVarCount > 0) ...[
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
                        Text(
                          'Available fields: {member_name}, {notification_title}, {notification_message}, {gym_name}, {branch_name}. Static text is also allowed.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (composeError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        composeError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  GradientButton(
                    label: submitting
                        ? 'Creating campaign...'
                        : 'Create draft campaign',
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
                            } else if (!includeInApp && templateId == null) {
                              err = 'Enable at least one delivery channel.';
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
                                    'audience_type': _role == 'platform_admin'
                                        ? 'all_members'
                                        : audienceType,
                                    if (_role != 'platform_admin')
                                      'branch_id': audienceType == 'branch'
                                          ? selectedBranchId
                                          : null,
                                    if (_role != 'platform_admin' &&
                                        audienceType == 'selected_members')
                                      'member_ids': selectedMemberIds.toList(),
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
                                          'whatsapp_template_id': templateId,
                                          'template_parameters': parsedParams,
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
    final templates = (_account['templates'] as List? ?? const [])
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
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [parameterValues],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final expectedCount = _templateVariableCount(templates, templateId);
            return MemberTaskSheet(
              title: existing == null
                  ? 'Add automation rule'
                  : 'Configure automation',
              busy: saving,
              sections: [
                MemberSheetPanel(
                  title: 'Trigger & status',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      DropdownButtonFormField<String>(
                        initialValue: _notificationTypes.any(
                              (item) => item['value']?.toString() == type,
                            )
                            ? type
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Trigger'),
                        items: _notificationTypes
                            .map(
                              (item) => DropdownMenuItem<String>(
                                value: item['value']?.toString(),
                                child: Text(item['label']?.toString() ?? ''),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (value) => setSheetState(() {
                                type = value ?? type;
                                formError = null;
                              }),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Rule active'),
                          subtitle: const Text(
                            'Pause without deleting its setup.',
                          ),
                          value: isEnabled,
                          onChanged: saving
                              ? null
                              : (value) => setSheetState(() {
                                  isEnabled = value;
                                  formError = null;
                                }),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Delivery channels',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('In-app notification'),
                          value: inApp,
                          onChanged: saving
                              ? null
                              : (value) => setSheetState(() {
                                  inApp = value;
                                  formError = null;
                                }),
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('WhatsApp utility template'),
                          value: whatsApp,
                          onChanged: saving
                              ? null
                              : (value) {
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
                          onChanged: saving
                              ? null
                              : (value) => setSheetState(() {
                                  templateId = value;
                                  parameterValues.clear();
                                  formError = null;
                                }),
                        ),
                      if (whatsApp && expectedCount > 0) ...[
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
                        Text(
                          'Available fields: {member_name}, {notification_title}, {notification_message}, {gym_name}, {branch_name}. Static text is also allowed.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (formError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        formError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  GradientButton(
                    label: saving
                        ? 'Saving...'
                        : (existing == null ? 'Enable rule' : 'Save rule'),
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
            );
          },
        ),
      ),
    );
    if (save != true) return;
    await _load();
  }

  Future<void> _editTemplate([Map<String, dynamic>? existing]) async {
    final name = TextEditingController(text: existing?['name']?.toString());
    final language = TextEditingController(
      text: existing?['language']?.toString() ?? 'en_US',
    );
    final bodyText = _extractTemplateBody(existing);
    final body = TextEditingController(text: bodyText);
    final samples = TextEditingController();
    var category = existing?['category']?.toString().toLowerCase() ?? 'utility';
    String? formError;
    var saving = false;

    final save = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [name, language, body, samples],
        child: StatefulBuilder(
          builder: (context, setSheetState) => MemberTaskSheet(
            title: existing == null ? 'Create Meta template' : 'Edit template',
            busy: saving,
            sections: [
              MemberSheetPanel(
                title: 'Template identity',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    TextField(
                      controller: name,
                      enabled: existing == null && !saving,
                      decoration: const InputDecoration(
                        labelText:
                            'Template name (lowercase_with_underscores) *',
                      ),
                      onChanged: (_) {
                        if (formError != null) {
                          setSheetState(() => formError = null);
                        }
                      },
                    ),
                    TextField(
                      controller: language,
                      enabled: existing == null && !saving,
                      decoration: const InputDecoration(
                        labelText: 'Language *',
                      ),
                      onChanged: (_) {
                        if (formError != null) {
                          setSheetState(() => formError = null);
                        }
                      },
                    ),
                    AtlasPillTabBar(
                      surface: AppColors.surfaceOverlay,
                      borderColor: AppColors.stroke,
                      expand: true,
                      children: [
                        AtlasPillTab(
                          label: 'Utility',
                          icon: Icons.notifications_active_outlined,
                          active: category == 'utility',
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setSheetState(() {
                            category = 'utility';
                            formError = null;
                          }),
                        ),
                        AtlasPillTab(
                          label: 'Marketing',
                          icon: Icons.campaign_outlined,
                          active: category == 'marketing',
                          compact: true,
                          activeColor: AppColors.primary,
                          activeBorderColor: AppColors.primaryBright,
                          inactiveColor: AppColors.textSecondary,
                          onTap: () => setSheetState(() {
                            category = 'marketing';
                            formError = null;
                          }),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MemberSheetPanel(
                title: 'Message body',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    TextField(
                      controller: body,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Message body *',
                        hintText:
                            'Hi {{1}}, your membership expires on {{2}}.',
                      ),
                      onChanged: (_) {
                        if (formError != null) {
                          setSheetState(() => formError = null);
                        }
                      },
                    ),
                    TextField(
                      controller: samples,
                      decoration: const InputDecoration(
                        labelText: 'Sample values, comma separated',
                        hintText: 'Aman, 31 August',
                      ),
                    ),
                  ],
                ),
              ),
            ],
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (formError != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      formError!,
                      style: const TextStyle(color: AppColors.error),
                    ),
                  ),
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
                              () => formError = 'Enter a template message body.',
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
    final windowOpen = _isConversationWindowOpen(convMap, conversation);
    final envelope = Map<String, dynamic>.from(
      detail['messages'] as Map? ?? const {},
    );
    final messages =
        ((envelope['data'] ?? detail['messages']) as List? ?? const [])
            .whereType<Map>()
            .toList();
    final templates = (_account['templates'] as List? ?? const [])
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

    final contactTitle =
        convMap['contact_name']?.toString() ??
        convMap['contact_wa_id']?.toString() ??
        'Conversation';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [controller, templateParametersController],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final paramCount = _templateVariableCount(templates, templateId);
            final theme = Theme.of(context).textTheme;
            return MemberTaskSheet(
              title: contactTitle,
              busy: sending,
              sections: [
                MemberSheetPanel(
                  title: 'Contact & window',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (convMap['contact_wa_id']?.toString().isNotEmpty ==
                          true)
                        StatusBadge(
                          label: convMap['contact_wa_id'].toString(),
                          color: AppColors.primary,
                          icon: Icons.phone_outlined,
                        ),
                      StatusBadge(
                        label: windowOpen
                            ? '24h window open'
                            : 'Template reply only',
                        color: windowOpen
                            ? AppColors.success
                            : AppColors.warning,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Messages (${messages.length})',
                  child: messages.isEmpty
                      ? Text(
                          'No messages in this thread yet.',
                          style: theme.bodySmall,
                        )
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 260),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: messages.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final message = messages.reversed.elementAt(index);
                              final isOutbound =
                                  (message['direction']?.toString() ?? '')
                                      .toLowerCase() ==
                                  'outbound';
                              return Align(
                                alignment: isOutbound
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  constraints: const BoxConstraints(
                                    maxWidth: 260,
                                  ),
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: isOutbound
                                        ? AppColors.primary.withValues(
                                            alpha: 0.12,
                                          )
                                        : AppColors.surfaceSoft,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: isOutbound
                                          ? AppColors.primary.withValues(
                                              alpha: 0.35,
                                            )
                                          : AppColors.stroke,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    spacing: 4,
                                    children: [
                                      Text(
                                        message['body']?.toString() ??
                                            'Template message',
                                        style: theme.bodyMedium,
                                      ),
                                      Text(
                                        prettyDateTime(
                                          message['created_at'] ??
                                              message['sent_at'],
                                        ),
                                        style: theme.labelSmall?.copyWith(
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Reply',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      if (!windowOpen)
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: AppColors.warning.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.warning.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Text(
                            templates.isNotEmpty
                                ? 'The 24-hour customer service window has expired. Select an approved WhatsApp template below to message this contact.'
                                : 'The 24-hour customer service window has expired and no approved WhatsApp templates are available.',
                            style: theme.bodySmall,
                          ),
                        ),
                      if (windowOpen && templateId == null)
                        TextField(
                          controller: controller,
                          maxLines: 3,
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
                      if (templates.isNotEmpty)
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
                          onChanged: sending
                              ? null
                              : (value) => setSheetState(() {
                                  templateId = value;
                                  templateParametersController.clear();
                                  replyError = null;
                                }),
                        ),
                      if (templateId != null && paramCount > 0)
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
                  ),
                ),
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (replyError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        replyError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  GradientButton(
                    label: sending ? 'Sending...' : 'Send reply',
                    icon: Icons.send_rounded,
                    loading: sending,
                    expanded: true,
                    onPressed: sending || (!windowOpen && templates.isEmpty)
                        ? null
                        : () async {
                            final parsedParams = templateParametersController
                                .text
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
                                () => replyError = 'Enter a reply message.',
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

  int _templateVariableCount(
    List<Map<dynamic, dynamic>> templates,
    int? templateId,
  ) {
    final selected = templates.where(
      (item) => (item['id'] as num?)?.toInt() == templateId,
    );
    if (selected.isEmpty) return 0;
    final bodyText = _extractTemplateBody(selected.first);
    final matches = RegExp(r'\{\{(\d+)\}\}').allMatches(bodyText);
    return matches.map((match) => match.group(1)).toSet().length;
  }

  String _extractTemplateBody(Map<dynamic, dynamic>? template) {
    if (template == null) return '';
    final components = (template['components'] as List? ?? const [])
        .whereType<Map>();
    final bodyComponent = components.where(
      (item) => item['type']?.toString().toUpperCase() == 'BODY',
    );
    if (bodyComponent.isEmpty) return '';
    return bodyComponent.first['text']?.toString() ?? '';
  }

  bool _isConversationWindowOpen(
    Map<String, dynamic> primary, [
    Map<String, dynamic>? fallback,
  ]) {
    final rawExpiresAt =
        primary['service_window_expires_at'] ??
        fallback?['service_window_expires_at'];
    final expiresAt = rawExpiresAt != null
        ? tryParseIndiaDate(rawExpiresAt.toString())
        : null;
    return expiresAt != null && expiresAt.toUtc().isAfter(DateTime.now().toUtc());
  }

  Widget _buildPrimaryCta() {
    switch (_tab) {
      case _CommTab.campaigns:
        return GradientButton(
          label: 'New campaign',
          icon: Icons.add_rounded,
          expanded: true,
          onPressed: _busy ? null : _compose,
        );
      case _CommTab.inbox:
        return GradientButton(
          label: _connected ? 'Refresh inbox' : 'Connect WhatsApp',
          icon: _connected ? Icons.refresh_rounded : Icons.link_rounded,
          expanded: true,
          onPressed: _busy ? null : (_connected ? _load : _connect),
        );
      case _CommTab.automations:
        return GradientButton(
          label: 'Add automation rule',
          icon: Icons.auto_awesome_rounded,
          expanded: true,
          onPressed: _busy ? null : () => _editAutomation(),
        );
      case _CommTab.whatsapp:
        return GradientButton(
          label: _connected ? 'Sync templates' : 'Connect with Meta',
          icon: _connected ? Icons.sync_rounded : Icons.link_rounded,
          expanded: true,
          onPressed: _busy
              ? null
              : (_connected
                    ? () =>
                          _run(() => widget.repository.syncWhatsAppTemplates(_role))
                    : _connect),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const LoadingState(label: 'Loading communications...');
    }
    if (_error != null) return ErrorState(message: _error!, onRetry: _load);

    final activeRules = _automations
        .where((item) => item['is_enabled'] == true)
        .length;

    return SafeArea(
      top: false,
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            TeamRosterSummary(
              metrics: {
                'WhatsApp': _connected ? 'Active' : 'Offline',
                'Campaigns': _campaigns.length,
                'Automations': '$activeRules/${_automations.length}',
              },
            ),
            const Divider(height: 1, color: AppColors.stroke),
            const SizedBox(height: 12),
            _buildPrimaryCta(),
            const SizedBox(height: 12),
            AtlasPillTabBar(
              surface: AppColors.surfaceOverlay,
              borderColor: AppColors.stroke,
              expand: false,
              children: [
                AtlasPillTab(
                  label: 'Campaigns',
                  icon: Icons.campaign_outlined,
                  active: _tab == _CommTab.campaigns,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () => setState(() => _tab = _CommTab.campaigns),
                ),
                AtlasPillTab(
                  label: 'Inbox',
                  icon: Icons.mark_chat_unread_outlined,
                  active: _tab == _CommTab.inbox,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () => setState(() => _tab = _CommTab.inbox),
                ),
                AtlasPillTab(
                  label: 'Automations',
                  icon: Icons.auto_awesome_outlined,
                  active: _tab == _CommTab.automations,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () => setState(() => _tab = _CommTab.automations),
                ),
                AtlasPillTab(
                  label: 'WhatsApp',
                  icon: Icons.chat_outlined,
                  active: _tab == _CommTab.whatsapp,
                  activeColor: AppColors.primary,
                  activeBorderColor: AppColors.primaryBright,
                  inactiveColor: AppColors.textSecondary,
                  onTap: () => setState(() => _tab = _CommTab.whatsapp),
                ),
              ],
            ),
            const SizedBox(height: 14),
            switch (_tab) {
              _CommTab.campaigns => _buildCampaignsTab(context),
              _CommTab.inbox => _buildInboxTab(context),
              _CommTab.automations => _buildAutomationsTab(context),
              _CommTab.whatsapp => _buildWhatsAppTab(context),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildCampaignsTab(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final filtered = _campaigns.where((c) {
      if (_campaignStatusFilter == null) return true;
      return (c['status']?.toString() ?? 'draft').toLowerCase() ==
          _campaignStatusFilter;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_campaigns.isNotEmpty) ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final entry in const <(String?, String)>[
                  (null, 'All'),
                  ('draft', 'Draft'),
                  ('scheduled', 'Scheduled'),
                  ('sent', 'Sent'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(entry.$2),
                      selected: _campaignStatusFilter == entry.$1,
                      onSelected: (_) =>
                          setState(() => _campaignStatusFilter = entry.$1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (filtered.isEmpty)
          EmptyState(
            title: _campaigns.isEmpty
                ? 'No campaigns yet'
                : 'No matching campaigns',
            message: _campaigns.isEmpty
                ? 'Create a campaign to reach members via in-app or approved WhatsApp templates.'
                : 'Try switching status filters above.',
            icon: Icons.campaign_outlined,
          )
        else
          for (final campaign in filtered)
            _buildCampaignCard(theme, campaign),
      ],
    );
  }

  Widget _buildCampaignCard(TextTheme theme, Map<String, dynamic> campaign) {
    final status = (campaign['status']?.toString() ?? 'draft').toLowerCase();
    final canCancel = status == 'draft' || status == 'scheduled';
    final statusColor = switch (status) {
      'sent' => AppColors.success,
      'draft' => AppColors.warning,
      'scheduled' => AppColors.info,
      'cancelled' || 'failed' => AppColors.error,
      _ => AppColors.primary,
    };
    final audience = switch (campaign['audience_type']?.toString()) {
      'gym' || 'gym_wide' => 'All gym members',
      'branch' => 'Specific branch',
      'selected_members' => 'Selected members',
      'all_members' => 'All members',
      final raw? => _cHumanize(raw),
      _ => 'Members',
    };
    final channelsMap = campaign['channels'] as Map?;
    final channelLabel = [
      if (channelsMap?['in_app'] != null) 'In-app',
      if (channelsMap?['whatsapp'] != null) 'WhatsApp',
    ].join(' + ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: campaign['name']?.toString() ?? 'Campaign',
        subtitle: audience,
        icon: Icons.campaign_outlined,
        badge: StatusBadge(label: _cHumanize(status), color: statusColor),
        details: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _commMetric(
                theme,
                'Deliveries',
                '${campaign['recipients_count'] ?? 0}',
                subtitle: channelLabel.isEmpty ? null : channelLabel,
              ),
              const VerticalDivider(width: 1, color: AppColors.stroke),
              const SizedBox(width: 12),
              _commMetric(
                theme,
                campaign['scheduled_for'] != null ? 'Scheduled for' : 'Created',
                prettyDateTime(
                  campaign['scheduled_for'] ?? campaign['created_at'],
                ),
              ),
            ],
          ),
        ),
        actions: (status == 'draft' || canCancel)
            ? Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    if (status == 'draft')
                      TextButton.icon(
                        onPressed: _busy ? null : () => _sendCampaign(campaign),
                        icon: const Icon(Icons.send_rounded, size: 18),
                        label: const Text('Send now'),
                      ),
                    if (canCancel)
                      TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _cancelCampaign(campaign),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.error,
                        ),
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                        label: const Text('Cancel'),
                      ),
                  ],
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildInboxTab(BuildContext context) {
    final theme = Theme.of(context).textTheme;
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _inboxSearchController,
          decoration: InputDecoration(
            hintText: 'Search contact, phone, or message…',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _inboxSearch.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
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
        const SizedBox(height: 12),
        if (_inboxError != null)
          ErrorState(message: _inboxError!, onRetry: _load)
        else if (filteredConversations.isEmpty)
          EmptyState(
            title: _conversations.isEmpty
                ? 'No conversations yet'
                : 'No matching conversations',
            message: _conversations.isEmpty
                ? 'Member replies will appear here after WhatsApp webhook delivery.'
                : 'Try clearing or adjusting your search query.',
            icon: Icons.mark_chat_unread_outlined,
          )
        else
          for (final conversation in filteredConversations)
            _buildConversationCard(theme, conversation),
      ],
    );
  }

  Widget _buildConversationCard(
    TextTheme theme,
    Map<String, dynamic> conversation,
  ) {
    final name =
        conversation['contact_name']?.toString() ??
        conversation['contact_wa_id']?.toString() ??
        'WhatsApp contact';
    final status = (conversation['status']?.toString() ?? 'open')
        .toLowerCase();
    final windowOpen = _isConversationWindowOpen(conversation);
    final preview =
        conversation['last_message_preview']?.toString().trim() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: name,
        subtitle: conversation['contact_wa_id']?.toString(),
        icon: Icons.chat_bubble_outline_rounded,
        leading: AttendanceMemberAvatar(
          member: {'name': name, 'avatar': conversation['avatar']},
          name: name,
        ),
        badge: StatusBadge(
          label: _cHumanize(status),
          color: status == 'open' ? AppColors.success : AppColors.textMuted,
        ),
        onTap: () => _openConversation(conversation),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _commMetric(
                    theme,
                    'Messages',
                    '${conversation['messages_count'] ?? 0}',
                  ),
                  const VerticalDivider(width: 1, color: AppColors.stroke),
                  const SizedBox(width: 12),
                  _commMetric(
                    theme,
                    '24h window',
                    windowOpen ? 'Open' : 'Template only',
                  ),
                ],
              ),
            ),
            if (preview.isNotEmpty) ...[
              const Divider(height: 16, color: AppColors.stroke),
              Text(
                preview,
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
            children: [
              TextButton.icon(
                onPressed: () => _openConversation(conversation),
                icon: const Icon(Icons.reply_rounded, size: 18),
                label: const Text('Open thread'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAutomationsTab(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.info.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.info.withValues(alpha: 0.25)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.info,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Lifecycle rules run automatically on gym events and respect member communication consent.',
                  style: theme.bodySmall?.copyWith(color: AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_automations.isEmpty)
          const EmptyState(
            title: 'No automation rules yet',
            message:
                'Add a lifecycle rule to automate expiry, payment, and activity follow-ups.',
            icon: Icons.auto_awesome_outlined,
          )
        else
          for (final automation in _automations)
            _buildAutomationCard(theme, automation),
      ],
    );
  }

  Widget _buildAutomationCard(
    TextTheme theme,
    Map<String, dynamic> automation,
  ) {
    final type = automation['notification_type']?.toString() ?? '';
    final label =
        _notificationTypes
            .where((t) => t['value']?.toString() == type)
            .firstOrNull?['label']
            ?.toString() ??
        _cHumanize(type);
    final isEnabled = automation['is_enabled'] == true;
    final inAppOn = automation['in_app_enabled'] == true;
    final whatsAppOn = automation['whatsapp_enabled'] == true;
    final channelSummary = [
      if (inAppOn) 'In-app',
      if (whatsAppOn) 'WhatsApp',
    ].join(' + ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: label,
        subtitle: channelSummary.isEmpty ? 'No channels enabled' : channelSummary,
        icon: Icons.auto_awesome_rounded,
        badge: StatusBadge(
          label: isEnabled ? 'Active' : 'Paused',
          color: isEnabled ? AppColors.success : AppColors.textMuted,
        ),
        onTap: _busy
            ? null
            : () => _editAutomation(Map<String, dynamic>.from(automation)),
        details: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _commMetric(theme, 'In-app', inAppOn ? 'Enabled' : 'Off'),
              const VerticalDivider(width: 1, color: AppColors.stroke),
              const SizedBox(width: 12),
              _commMetric(theme, 'WhatsApp', whatsAppOn ? 'Enabled' : 'Off'),
            ],
          ),
        ),
        actions: Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () => _editAutomation(
                        Map<String, dynamic>.from(automation),
                      ),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: const Text('Configure'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWhatsAppTab(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final phones = (_account['phone_numbers'] as List? ?? const []).length;
    final templates = (_account['templates'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MemberSheetPanel(
          title: 'WhatsApp Business',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _connected
                          ? (_account['business_name']?.toString() ??
                                'Business account')
                          : 'Not connected',
                      style: theme.titleSmall,
                    ),
                  ),
                  StatusBadge(
                    label: _connected ? 'Active' : 'Disconnected',
                    color: _connected ? AppColors.success : AppColors.warning,
                  ),
                ],
              ),
              Text(
                _connected
                    ? '$phones phone number(s) · ${templates.length} template(s) synced'
                    : 'Use secure Meta Embedded Signup. Gym Atlas never asks you to paste a raw API token.',
                style: theme.bodySmall,
              ),
              if (_connected)
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _confirmDisconnect,
                    icon: const Icon(Icons.link_off_rounded, size: 18),
                    label: const Text('Disconnect'),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Message templates (${templates.length})',
                style: theme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: _connected && !_busy ? () => _editTemplate() : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New template'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (templates.isEmpty)
          const EmptyState(
            title: 'No templates synced',
            message:
                'Connect WhatsApp Business, then sync or create approved templates.',
            icon: Icons.description_outlined,
          )
        else
          for (final template in templates)
            _buildTemplateCard(theme, template),
      ],
    );
  }

  Widget _buildTemplateCard(TextTheme theme, Map<String, dynamic> template) {
    final status = (template['status']?.toString() ?? 'pending').toLowerCase();
    final statusColor = switch (status) {
      'approved' => AppColors.success,
      'pending' => AppColors.warning,
      'rejected' || 'disabled' => AppColors.error,
      _ => AppColors.info,
    };
    final bodyText = _extractTemplateBody(template).trim();
    final varsCount = RegExp(
      r'\{\{(\d+)\}\}',
    ).allMatches(bodyText).map((m) => m.group(1)).toSet().length;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AttendanceEntryCard(
        title: template['name']?.toString() ?? 'Template',
        subtitle:
            '${template['category'] ?? 'utility'} · ${template['language'] ?? 'en_US'}',
        icon: Icons.description_outlined,
        badge: StatusBadge(label: _cHumanize(status), color: statusColor),
        onTap: _busy ? null : () => _editTemplate(template),
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              bodyText.isEmpty ? 'No body preview available.' : bodyText,
              style: theme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (varsCount > 0) ...[
              const SizedBox(height: 6),
              Text(
                '$varsCount template variable${varsCount == 1 ? '' : 's'}',
                style: theme.labelSmall?.copyWith(color: AppColors.textMuted),
              ),
            ],
          ],
        ),
        actions: Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton.icon(
                onPressed: _busy ? null : () => _editTemplate(template),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Edit'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _commMetric(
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

String _cHumanize(String raw) {
  final words = raw
      .replaceAll('_', ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .map((part) => '${part[0].toUpperCase()}${part.substring(1)}');
  return words.isEmpty ? 'Unknown' : words.join(' ');
}
