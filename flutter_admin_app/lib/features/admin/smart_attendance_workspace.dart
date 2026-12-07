import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gym_flutter_core/atlas_pill_tabs.dart';

import '../../core/models/session_models.dart';
import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_metric_strip.dart';
import 'admin_repository.dart';
import 'attendance_entry_card.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';
import 'team_roster_summary.dart';

class SmartAttendanceWorkspace extends StatefulWidget {
  const SmartAttendanceWorkspace({
    super.key,
    required this.appUser,
    required this.repository,
  });

  final AppUser appUser;
  final AdminRepository repository;

  @override
  State<SmartAttendanceWorkspace> createState() =>
      _SmartAttendanceWorkspaceState();
}

class _SmartAttendanceWorkspaceState extends State<SmartAttendanceWorkspace> {
  final TextEditingController _searchController = TextEditingController();

  int _tab = 0;
  bool _loading = true;
  bool _saving = false;
  String? _error;
  int _loadRequest = 0;

  String? _statusFilter;
  int? _branchFilter;
  String? _platformFilter;

  List<Map<String, dynamic>> _hubs = const [];
  List<Map<String, dynamic>> _branches = const [];
  List<Map<String, dynamic>> _recentVisits = const [];

  int get _activeFilterCount =>
      (_statusFilter != null ? 1 : 0) +
      (_branchFilter != null ? 1 : 0) +
      (_platformFilter != null ? 1 : 0);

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

  Future<List<Map<String, dynamic>>> _safeBranches() async {
    try {
      final page = await widget.repository.fetchCollection(
        '/gym/branches',
        perPage: 100,
      );
      if (page.items.isNotEmpty) return page.items;
    } catch (_) {
      // Fall back to the signed-in user's branch list.
    }
    final gymId = widget.repository.activeGymId;
    return widget.appUser.branches
        .where((b) => gymId == null || _sInt(b['gym_id']) == gymId)
        .toList();
  }

  Future<List<Map<String, dynamic>>> _safeSmartVisits() async {
    try {
      final page = await widget.repository.fetchGymAttendance(
        page: 1,
        perPage: 25,
        queryParameters: const {'check_in_method': 'smart_attendance'},
      );
      return page.items;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _load() async {
    final request = ++_loadRequest;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchSmartAttendanceHubs(),
        _safeBranches(),
        _safeSmartVisits(),
      ]);
      if (!mounted || request != _loadRequest) return;
      final hubResponse = results[0] as Map<String, dynamic>;
      final hubs = (hubResponse['hubs'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      setState(() {
        _hubs = hubs;
        _branches = results[1] as List<Map<String, dynamic>>;
        _recentVisits = results[2] as List<Map<String, dynamic>>;
      });
    } catch (error) {
      if (mounted && request == _loadRequest) {
        setState(() => _error = userFacingError(error));
      }
    } finally {
      if (mounted && request == _loadRequest) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _mutate(Future<void> Function() action) async {
    if (!mounted || _saving) return;
    setState(() => _saving = true);
    try {
      await action();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(userFacingError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _clearSearchAndFilters() {
    setState(() {
      _searchController.clear();
      _statusFilter = null;
      _branchFilter = null;
      _platformFilter = null;
    });
  }

  String _effectiveStatus(Map<String, dynamic> hub) {
    final status = _sText(hub['status'])?.toLowerCase();
    if (status != null) return status;
    return hub['is_active'] == true ? 'online' : 'disabled';
  }

  String _branchName(Map<String, dynamic> item) =>
      _sText(item['branch_name']) ??
      _sText(_sMap(item['branch'])['name']) ??
      'All branches';

  String _platformLabel(Object? raw) => switch (raw?.toString().toLowerCase()) {
    'android' => 'Android',
    'esp32' => 'ESP32',
    'ble_hardware' => 'BLE Hardware',
    final other? when other.isNotEmpty => _titleLabel(other),
    _ => 'Android',
  };

  IconData _platformIcon(Object? raw) => switch (raw?.toString().toLowerCase()) {
    'android' => Icons.android_rounded,
    'esp32' => Icons.memory_rounded,
    'ble_hardware' => Icons.bluetooth_connected_rounded,
    _ => Icons.router_rounded,
  };

  Color _hubStatusColor(String status) => switch (status.toLowerCase()) {
    'online' => AppColors.success,
    'pending' => AppColors.primary,
    'offline' => AppColors.warning,
    'disabled' => AppColors.textMuted,
    _ => AppColors.info,
  };

  List<Map<String, dynamic>> get _filteredHubs {
    final query = _searchController.text.trim().toLowerCase();
    return _hubs.where((hub) {
      final status = _effectiveStatus(hub);
      if (_statusFilter != null && status != _statusFilter) return false;
      if (_branchFilter != null && _sInt(hub['branch_id']) != _branchFilter) {
        return false;
      }
      final platform = _sText(hub['platform'])?.toLowerCase();
      if (_platformFilter != null && platform != _platformFilter) return false;
      if (query.isEmpty) return true;
      final haystack = [
        hub['name'],
        hub['public_id'],
        hub['uuid'],
        _branchName(hub),
        _platformLabel(hub['platform']),
      ].whereType<Object>().join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredVisits {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) return _recentVisits;
    return _recentVisits.where((visit) {
      final member = _sMap(visit['member']);
      final branch = _sMap(visit['branch']);
      final haystack = [
        member['name'],
        member['email'],
        branch['name'],
        visit['source_device'],
      ].whereType<Object>().join(' ').toLowerCase();
      return haystack.contains(query);
    }).toList();
  }

  Future<void> _openFilterSheet() async {
    var statusDraft = _statusFilter;
    var branchDraft = _branchFilter;
    var platformDraft = _platformFilter;

    final applied = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) {
          final theme = Theme.of(context).textTheme;
          final safeBranch =
              branchDraft != null &&
                  _branches.any((b) => _sInt(b['id']) == branchDraft)
              ? branchDraft
              : null;

          return SafeArea(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                20 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Filter hubs',
                          style: theme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const AdminSheetCloseButton(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('Health status', style: theme.labelLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in const [
                        ('online', 'Online'),
                        ('pending', 'Pending'),
                        ('offline', 'Offline'),
                        ('disabled', 'Disabled'),
                      ])
                        _HubFilterPill(
                          label: option.$2,
                          selected: statusDraft == option.$1,
                          onTap: () => updateSheet(() {
                            statusDraft = statusDraft == option.$1
                                ? null
                                : option.$1;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('Platform', style: theme.labelLarge),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final option in const [
                        ('android', 'Android'),
                        ('esp32', 'ESP32'),
                        ('ble_hardware', 'BLE Hardware'),
                      ])
                        _HubFilterPill(
                          label: option.$2,
                          selected: platformDraft == option.$1,
                          onTap: () => updateSheet(() {
                            platformDraft = platformDraft == option.$1
                                ? null
                                : option.$1;
                          }),
                        ),
                    ],
                  ),
                  if (_branches.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    DropdownButtonFormField<int?>(
                      initialValue: safeBranch,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Branch scope',
                        prefixIcon: Icon(Icons.storefront_outlined),
                      ),
                      items: [
                        const DropdownMenuItem<int?>(
                          value: null,
                          child: Text('All branches'),
                        ),
                        for (final branch in _branches)
                          if (_sInt(branch['id']) case final id?)
                            DropdownMenuItem<int?>(
                              value: id,
                              child: Text(_sText(branch['name']) ?? 'Branch'),
                            ),
                      ],
                      onChanged: (value) =>
                          updateSheet(() => branchDraft = value),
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
          );
        },
      ),
    );

    if (!mounted || applied == null) return;
    setState(() {
      _statusFilter = applied ? statusDraft : null;
      _branchFilter = applied ? branchDraft : null;
      _platformFilter = applied ? platformDraft : null;
    });
  }

  Future<void> _openHubDetailSheet(Map<String, dynamic> hub) async {
    final hubId = _sInt(hub['id']);
    final uuid = _sText(hub['uuid']) ?? '';
    final publicId = _sText(hub['public_id']) ?? '—';
    final status = _effectiveStatus(hub);
    final statusColor = _hubStatusColor(status);
    final isActive = hub['is_active'] == true;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: _sText(hub['name']) ?? 'Smart Attendance Hub',
        sections: [
          MemberSheetPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        _platformIcon(hub['platform']),
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _sText(hub['name']) ?? 'Smart Hub',
                            style: Theme.of(sheetContext).textTheme.titleMedium,
                          ),
                          Text(
                            '${_branchName(hub)} · ${_platformLabel(hub['platform'])}',
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: _titleLabel(status),
                      color: statusColor,
                    ),
                  ],
                ),
                const Divider(height: 4, color: AppColors.stroke),
                AdminMetricStrip(
                  metrics: [
                    (label: 'Branch', value: _branchName(hub)),
                    (
                      label: 'Firmware',
                      value: _sText(hub['firmware_version']) ?? 'Not reported',
                    ),
                    (
                      label: 'Last heartbeat',
                      value: hub['last_seen_at'] != null
                          ? prettyDateTime(hub['last_seen_at'])
                          : 'Awaiting activation',
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Hardware identifiers',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                _CopyableInfoRow(
                  label: 'Public ID',
                  value: publicId,
                  onCopy: () => _copyValue('Public ID', publicId),
                ),
                if (uuid.isNotEmpty)
                  _CopyableInfoRow(
                    label: 'Hub UUID',
                    value: uuid,
                    onCopy: () => _copyValue('Hub UUID', uuid),
                  ),
              ],
            ),
          ),
          if (uuid.isNotEmpty) ...[
            const SizedBox(height: 12),
            MemberSheetPanel(
              title: 'Device API endpoints',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  _CopyableInfoRow(
                    label: 'Activate',
                    value: '/api/smart-attendance/hubs/$uuid/activate',
                    onCopy: () => _copyValue(
                      'Activate endpoint',
                      '/api/smart-attendance/hubs/$uuid/activate',
                    ),
                  ),
                  _CopyableInfoRow(
                    label: 'Heartbeat',
                    value: '/api/smart-attendance/hubs/$uuid/heartbeat',
                    onCopy: () => _copyValue(
                      'Heartbeat endpoint',
                      '/api/smart-attendance/hubs/$uuid/heartbeat',
                    ),
                  ),
                  _CopyableInfoRow(
                    label: 'Config',
                    value: '/api/smart-attendance/hubs/$uuid/config',
                    onCopy: () => _copyValue(
                      'Config endpoint',
                      '/api/smart-attendance/hubs/$uuid/config',
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (hubId != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                foregroundColor: isActive ? AppColors.error : AppColors.success,
                side: BorderSide(
                  color: isActive ? AppColors.error : AppColors.success,
                ),
              ),
              onPressed: () {
                Navigator.of(sheetContext).pop();
                _toggleHub(hub);
              },
              icon: Icon(
                isActive ? Icons.pause_circle_outline : Icons.play_circle_outline,
                size: 18,
              ),
              label: Text(isActive ? 'Disable hub' : 'Enable hub'),
            ),
          ],
        ],
        footer: hubId == null
            ? null
            : Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 46),
                      ),
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _rotateHubSecret(hub);
                      },
                      icon: const Icon(Icons.key_rounded, size: 18),
                      label: const Text('Rotate secret'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GradientButton(
                      label: 'Edit hub',
                      icon: Icons.edit_outlined,
                      expanded: true,
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _openHubFormSheet(hub);
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _openHubFormSheet([Map<String, dynamic>? hub]) async {
    final nameCtrl = TextEditingController(text: _sText(hub?['name']) ?? '');
    final firmwareCtrl = TextEditingController(
      text: _sText(hub?['firmware_version']) ?? '',
    );
    var branchId = _sInt(hub?['branch_id']);
    var platform = _sText(hub?['platform'])?.toLowerCase() ?? 'android';
    var saving = false;
    String? sheetError;
    Map<String, dynamic>? createdResult;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => DisposableControllerScope(
        controllers: [nameCtrl, firmwareCtrl],
        child: StatefulBuilder(
          builder: (context, setSheetState) {
            final safeBranch =
                branchId != null &&
                    _branches.any((b) => _sInt(b['id']) == branchId)
                ? branchId
                : null;

            return MemberTaskSheet(
              title: hub == null
                  ? 'Register Smart Hub'
                  : 'Edit Smart Hub',
              busy: saving,
              sections: [
                MemberSheetPanel(
                  title: 'Hub details',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Hub name *',
                          hintText: 'Front Desk Android Kiosk',
                          prefixIcon: Icon(Icons.router_rounded),
                        ),
                      ),
                      if (_branches.isNotEmpty)
                        DropdownButtonFormField<int?>(
                          initialValue: safeBranch,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Branch assignment',
                            prefixIcon: Icon(Icons.storefront_outlined),
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('All branches'),
                            ),
                            for (final branch in _branches)
                              if (_sInt(branch['id']) case final id?)
                                DropdownMenuItem<int?>(
                                  value: id,
                                  child: Text(
                                    _sText(branch['name']) ?? 'Branch',
                                  ),
                                ),
                          ],
                          onChanged: (value) =>
                              setSheetState(() => branchId = value),
                        ),
                      TextField(
                        controller: firmwareCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Firmware version (optional)',
                          hintText: 'e.g. 2.4.1',
                          prefixIcon: Icon(Icons.system_update_alt_rounded),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                MemberSheetPanel(
                  title: 'Hardware platform',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      for (final option in const [
                        (
                          key: 'android',
                          title: 'Android',
                          subtitle: 'Tablet or phone running Gym Atlas Hub kiosk mode',
                          icon: Icons.android_rounded,
                        ),
                        (
                          key: 'esp32',
                          title: 'ESP32',
                          subtitle: 'Dedicated Wi-Fi + BLE microcontroller unit',
                          icon: Icons.memory_rounded,
                        ),
                        (
                          key: 'ble_hardware',
                          title: 'BLE Hardware',
                          subtitle: 'Standalone iBeacon / BLE broadcast hardware',
                          icon: Icons.bluetooth_connected_rounded,
                        ),
                      ])
                        _PlatformOptionTile(
                          title: option.title,
                          subtitle: option.subtitle,
                          icon: option.icon,
                          selected: platform == option.key,
                          onTap: () =>
                              setSheetState(() => platform = option.key),
                        ),
                    ],
                  ),
                ),
              ],
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (sheetError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        sheetError!,
                        style: const TextStyle(color: AppColors.error),
                      ),
                    ),
                  GradientButton(
                    label: saving
                        ? 'Saving...'
                        : (hub == null ? 'Register hub' : 'Save changes'),
                    icon: Icons.check_rounded,
                    loading: saving,
                    expanded: true,
                    onPressed: saving
                        ? null
                        : () async {
                            if (nameCtrl.text.trim().isEmpty) {
                              setSheetState(
                                () => sheetError = 'Enter a hub name.',
                              );
                              return;
                            }
                            setSheetState(() {
                              saving = true;
                              sheetError = null;
                            });
                            final payload = <String, dynamic>{
                              'name': nameCtrl.text.trim(),
                              'branch_id': branchId,
                              'platform': platform,
                              'firmware_version': firmwareCtrl.text.trim(),
                            };
                            try {
                              if (hub == null) {
                                createdResult = await widget.repository
                                    .createSmartAttendanceHub(payload);
                              } else {
                                await widget.repository
                                    .updateSmartAttendanceHub(
                                      _sInt(hub['id'])!,
                                      payload,
                                    );
                              }
                              if (sheetContext.mounted) {
                                Navigator.of(sheetContext).pop(true);
                              }
                            } catch (error) {
                              if (sheetContext.mounted) {
                                setSheetState(() {
                                  saving = false;
                                  sheetError = userFacingError(error);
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

    if (saved == true && mounted) {
      await _load();
      if (createdResult != null && mounted) {
        await _showSecretSheet(
          title: 'Save this hub secret',
          result: createdResult!,
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Smart Attendance Hub updated.')),
          );
      }
    }
  }

  Future<void> _toggleHub(Map<String, dynamic> hub) async {
    final id = _sInt(hub['id']);
    if (id == null) return;
    if (hub['is_active'] == true) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => const ConfirmationDialog(
          title: 'Disable this hub?',
          message:
              'Members will stop checking in through this Smart Attendance Hub until it is enabled again.',
          confirmLabel: 'Disable hub',
          isDestructive: true,
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _mutate(() => widget.repository.toggleSmartAttendanceHub(id));
  }

  Future<void> _rotateHubSecret(Map<String, dynamic> hub) async {
    final id = _sInt(hub['id']);
    if (id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const ConfirmationDialog(
        title: 'Rotate hub secret?',
        message:
            'Hardware hubs configured with the current secret will stop authenticating until updated with the new secret.',
        confirmLabel: 'Rotate secret',
        isDestructive: true,
      ),
    );
    if (confirmed != true || !mounted) return;
    await _mutate(() async {
      final result = await widget.repository.rotateSmartAttendanceHubSecret(id);
      if (!mounted) return;
      await _showSecretSheet(
        title: 'Save new hub secret',
        result: result,
      );
    });
  }

  Future<void> _showSecretSheet({
    required String title,
    required Map<String, dynamic> result,
  }) async {
    final secret = _sText(result['device_secret']);
    if (secret == null || !mounted) return;
    final hub = _sMap(result['hub']);
    final publicId = _sText(hub['public_id']) ?? _sText(result['public_id']);
    final activation = _sText(result['activation_endpoint']);
    final heartbeat = _sText(result['heartbeat_endpoint']);
    final config = _sText(result['config_endpoint']);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (sheetContext) => MemberTaskSheet(
        title: title,
        sections: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Store this secret now — it will not be shown again once you close this sheet.',
                    style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          MemberSheetPanel(
            title: 'Credentials & setup',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                _CopyableInfoRow(
                  label: 'Device secret',
                  value: secret,
                  onCopy: () => _copyValue('Device secret', secret),
                ),
                if (publicId != null)
                  _CopyableInfoRow(
                    label: 'Public ID',
                    value: publicId,
                    onCopy: () => _copyValue('Public ID', publicId),
                  ),
                if (activation != null)
                  _CopyableInfoRow(
                    label: 'Activation URL',
                    value: activation,
                    onCopy: () => _copyValue('Activation URL', activation),
                  ),
                if (heartbeat != null)
                  _CopyableInfoRow(
                    label: 'Heartbeat URL',
                    value: heartbeat,
                    onCopy: () => _copyValue('Heartbeat URL', heartbeat),
                  ),
                if (config != null)
                  _CopyableInfoRow(
                    label: 'Config URL',
                    value: config,
                    onCopy: () => _copyValue('Config URL', config),
                  ),
              ],
            ),
          ),
        ],
        footer: GradientButton(
          label: 'Done',
          icon: Icons.check_rounded,
          expanded: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    );
  }

  Future<void> _copyValue(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label copied to clipboard.')));
  }

  Future<void> _checkoutVisit(Map<String, dynamic> visit) async {
    final logId = _sInt(visit['id']);
    if (logId == null) return;
    final memberName = _sText(_sMap(visit['member'])['name']) ?? 'this member';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: 'Check out member?',
        message: 'Save the current time as the checkout time for $memberName.',
        confirmLabel: 'Check out',
      ),
    );
    if (confirmed != true || !mounted) return;
    await _mutate(() => widget.repository.checkoutAttendanceVisit(logId));
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _loading && _hubs.isEmpty;
    final onlineCount = _hubs
        .where((hub) => _effectiveStatus(hub) == 'online')
        .length;
    final filteredHubs = _filteredHubs;
    final filteredVisits = _filteredVisits;
    final hasQueryOrFilter =
        _searchController.text.trim().isNotEmpty || _activeFilterCount > 0;
    final theme = Theme.of(context).textTheme;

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
                  TeamRosterSummary(
                    metrics: {
                      'Online': waiting ? null : onlineCount,
                      'Hubs': waiting ? null : _hubs.length,
                      'Smart visits': waiting ? null : _recentVisits.length,
                    },
                  ),
                  const Divider(height: 1, color: AppColors.stroke),
                  const SizedBox(height: 12),
                  GradientButton(
                    label: 'Register hub',
                    icon: Icons.bluetooth_searching_rounded,
                    expanded: true,
                    onPressed: _saving ? null : () => _openHubFormSheet(),
                  ),
                  const SizedBox(height: 12),
                  AtlasPillTabBar(
                    surface: AppColors.surfaceOverlay,
                    borderColor: AppColors.stroke,
                    expand: true,
                    children: [
                      AtlasPillTab(
                        label: 'Hubs',
                        icon: Icons.router_rounded,
                        active: _tab == 0,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => setState(() {
                          _tab = 0;
                          _searchController.clear();
                        }),
                      ),
                      AtlasPillTab(
                        label: 'Activity',
                        icon: Icons.history_rounded,
                        active: _tab == 1,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => setState(() {
                          _tab = 1;
                          _searchController.clear();
                        }),
                      ),
                      AtlasPillTab(
                        label: 'How it works',
                        icon: Icons.info_outline_rounded,
                        active: _tab == 2,
                        compact: true,
                        activeColor: AppColors.primary,
                        activeBorderColor: AppColors.primaryBright,
                        inactiveColor: AppColors.textSecondary,
                        onTap: () => setState(() => _tab = 2),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  if (_tab < 2) ...[
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _tab == 0
                                ? 'Registered hubs'
                                : 'Smart Attendance activity',
                            style: theme.titleLarge,
                          ),
                        ),
                        if (hasQueryOrFilter)
                          TextButton(
                            onPressed: _clearSearchAndFilters,
                            child: const Text('Reset'),
                          ),
                      ],
                    ),
                    if (_tab == 1) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Hands-free BLE check-ins · Auto-checkout after 2 hours max',
                        style: theme.bodySmall,
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: (_) => setState(() {}),
                            textInputAction: TextInputAction.search,
                            decoration: InputDecoration(
                              hintText: _tab == 0
                                  ? 'Search hub, public ID, branch…'
                                  : 'Search member, branch…',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _searchController.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear search',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() {});
                                      },
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                        if (_tab == 0) ...[
                          const SizedBox(width: 10),
                          AdminHeaderActionButton(
                            icon: Icons.tune_rounded,
                            tooltip: 'Filter hubs',
                            count: _activeFilterCount,
                            onTap: _openFilterSheet,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
            if (_tab == 2)
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 12,
                  children: [
                    _GuideStepCard(
                      step: '1',
                      icon: Icons.router_rounded,
                      title: 'Register & activate a hub',
                      body:
                          'Add an Android kiosk, ESP32 unit, or BLE beacon for a branch, then store its one-time device secret on the hardware.',
                    ),
                    _GuideStepCard(
                      step: '2',
                      icon: Icons.bluetooth_searching_rounded,
                      title: 'Hands-free member check-in',
                      body:
                          'Members with an active membership and the Gym Atlas Member App check in automatically when entering BLE range.',
                    ),
                    _GuideStepCard(
                      step: '3',
                      icon: Icons.schedule_rounded,
                      title: 'Automatic 2-hour max checkout',
                      body:
                          'Visits close automatically when a member leaves range, staff checks them out, or 2 hours pass since check-in.',
                    ),
                  ],
                ),
              )
            else if (_loading)
              const SliverToBoxAdapter(
                child: LoadingState(label: 'Loading Smart Attendance hubs...'),
              )
            else if (_error != null)
              SliverToBoxAdapter(
                child: ErrorState(message: _error!, onRetry: _load),
              )
            else if (_tab == 0 && filteredHubs.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  title: hasQueryOrFilter
                      ? 'No matching hubs'
                      : 'No Smart Attendance hubs',
                  message: hasQueryOrFilter
                      ? 'Try clearing your search or filters.'
                      : 'Register your first BLE or Android kiosk hub to enable hands-free check-ins.',
                  icon: Icons.bluetooth_searching_rounded,
                ),
              )
            else if (_tab == 1 && filteredVisits.isEmpty)
              SliverToBoxAdapter(
                child: EmptyState(
                  title: hasQueryOrFilter
                      ? 'No matching Smart visits'
                      : 'No Smart Attendance visits yet',
                  message: hasQueryOrFilter
                      ? 'Try a different search.'
                      : 'Hands-free BLE check-ins from your registered hubs will appear here.',
                  icon: Icons.history_rounded,
                ),
              )
            else
              SliverList.builder(
                itemCount: _tab == 0
                    ? filteredHubs.length
                    : filteredVisits.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _tab == 0
                      ? _buildHubCard(filteredHubs[index])
                      : _buildVisitCard(filteredVisits[index]),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  Widget _buildHubCard(Map<String, dynamic> hub) {
    final status = _effectiveStatus(hub);
    final statusColor = _hubStatusColor(status);
    final publicId = _sText(hub['public_id']) ?? '—';
    final platform = _platformLabel(hub['platform']);
    final firmware = _sText(hub['firmware_version']) ?? 'Not reported';
    final lastSeen = hub['last_seen_at'] != null
        ? prettyDateTime(hub['last_seen_at'])
        : 'Awaiting activation';
    final isActive = hub['is_active'] == true;

    return AttendanceEntryCard(
      icon: _platformIcon(hub['platform']),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: statusColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: statusColor.withValues(alpha: 0.28)),
        ),
        child: Icon(_platformIcon(hub['platform']), size: 20, color: statusColor),
      ),
      title: _sText(hub['name']) ?? 'Smart Hub',
      subtitle: '${_branchName(hub)} · $platform',
      badge: StatusBadge(label: _titleLabel(status), color: statusColor),
      onTap: () => _openHubDetailSheet(hub),
      trailing: PopupMenuButton<String>(
        tooltip: 'Hub actions',
        onSelected: (action) {
          if (action == 'details') {
            _openHubDetailSheet(hub);
          } else if (action == 'edit') {
            _openHubFormSheet(hub);
          } else if (action == 'toggle') {
            _toggleHub(hub);
          } else if (action == 'rotate') {
            _rotateHubSecret(hub);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'details', child: Text('Details & IDs')),
          const PopupMenuItem(value: 'edit', child: Text('Edit hub')),
          PopupMenuItem(
            value: 'toggle',
            child: Text(isActive ? 'Disable hub' : 'Enable hub'),
          ),
          const PopupMenuItem(
            value: 'rotate',
            child: Text('Rotate secret'),
          ),
        ],
      ),
      details: AdminMetricStrip(
        metrics: [
          (label: 'Public ID', value: publicId),
          (label: 'Platform', value: platform),
          (label: 'Firmware', value: firmware),
          (label: 'Last heartbeat', value: lastSeen),
        ],
      ),
      actions: Wrap(
        alignment: WrapAlignment.end,
        spacing: 4,
        children: [
          TextButton(
            onPressed: _saving ? null : () => _openHubDetailSheet(hub),
            child: const Text('Details & IDs'),
          ),
          TextButton(
            onPressed: _saving ? null : () => _openHubFormSheet(hub),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }

  Widget _buildVisitCard(Map<String, dynamic> visit) {
    final member = _sMap(visit['member']);
    final memberName = _sText(member['name']) ?? 'Member';
    final checkedOutAt = visit['checked_out_at'];
    final isAuto =
        visit['checkout_source'] == 'system_auto' ||
        visit['auto_checked_out'] == true;
    final detection = _sMap(visit['smart_attendance_detection']);
    final lastPresence = _sMap(detection['last_presence']);
    final rssi = detection['rssi'] ?? lastPresence['rssi'];

    final (badgeLabel, badgeColor) = checkedOutAt == null
        ? ('In gym', AppColors.success)
        : isAuto
        ? ('Auto-out', AppColors.info)
        : ('Checked out', AppColors.primary);

    return AttendanceEntryCard(
      icon: Icons.bluetooth_connected_rounded,
      leading: AttendanceMemberAvatar(member: member, name: memberName),
      title: memberName,
      subtitle: _branchName(visit),
      badge: StatusBadge(label: badgeLabel, color: badgeColor),
      details: AdminMetricStrip(
        metrics: [
          (label: 'Check-in', value: prettyDateTime(visit['checked_in_at'])),
          (
            label: 'Check-out',
            value: checkedOutAt == null
                ? 'Open visit'
                : '${prettyDateTime(checkedOutAt)}${isAuto ? ' (Auto · 2h)' : ''}',
          ),
          if (visit['last_presence_at'] != null)
            (
              label: 'Last seen',
              value: prettyDateTime(visit['last_presence_at']),
            ),
          if (rssi != null) (label: 'Signal', value: '$rssi dBm'),
        ],
      ),
      actions: checkedOutAt == null && _sInt(visit['id']) != null
          ? Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _saving ? null : () => _checkoutVisit(visit),
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Check out'),
              ),
            )
          : null,
    );
  }
}

class _HubFilterPill extends StatelessWidget {
  const _HubFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.12)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: selected ? AppColors.primary : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _PlatformOptionTile extends StatelessWidget {
  const _PlatformOptionTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.08)
          : AppColors.surfaceSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.primary : AppColors.stroke,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: selected
                      ? AppColors.primary.withValues(alpha: 0.14)
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: selected
                        ? AppColors.primary.withValues(alpha: 0.3)
                        : AppColors.stroke,
                  ),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(title, style: theme.titleSmall),
                    Text(subtitle, style: theme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.primary : AppColors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyableInfoRow extends StatelessWidget {
  const _CopyableInfoRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.stroke),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  label,
                  style: theme.labelSmall?.copyWith(color: AppColors.textMuted),
                ),
                SelectableText(
                  value,
                  style: theme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy $label',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

class _GuideStepCard extends StatelessWidget {
  const _GuideStepCard({
    required this.step,
    required this.icon,
    required this.title,
    required this.body,
  });

  final String step;
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return MemberSheetPanel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text('$step. $title', style: theme.titleSmall),
                Text(body, style: theme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Map<String, dynamic> _sMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

int? _sInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String? _sText(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

String _titleLabel(Object? value) {
  final words = (value?.toString() ?? '').replaceAll('_', ' ').trim();
  return words.isEmpty ? '' : '${words[0].toUpperCase()}${words.substring(1)}';
}
