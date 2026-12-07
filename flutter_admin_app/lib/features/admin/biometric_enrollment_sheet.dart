import 'package:flutter/material.dart';

import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

Future<void> showMemberBiometricEnrollment(
  BuildContext context, {
  required AdminRepository repository,
  required int memberId,
  int? deviceId,
  VoidCallback? onChanged,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: false,
  enableDrag: false,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (_) => _EnrollmentSheet(
    repository: repository,
    memberId: memberId,
    deviceId: deviceId,
    onChanged: onChanged,
  ),
);

class _EnrollmentSheet extends StatefulWidget {
  const _EnrollmentSheet({
    required this.repository,
    required this.memberId,
    this.deviceId,
    this.onChanged,
  });

  final AdminRepository repository;
  final int memberId;
  final int? deviceId;
  final VoidCallback? onChanged;

  @override
  State<_EnrollmentSheet> createState() => _EnrollmentSheetState();
}

class _EnrollmentSheetState extends State<_EnrollmentSheet> {
  List<AttendanceMember> _links = const [];
  List<AttendanceMember> _devices = const [];
  final _deviceIds = <int>{};
  final _methods = <String>{};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    if (widget.deviceId case final id?) _deviceIds.add(id);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final responses = await Future.wait([
        widget.repository.fetchMemberBiometricEnrollments(widget.memberId),
        widget.repository.fetchBiometricDevices(),
      ]);
      if (!mounted) return;
      final branchId = attendanceRecordId(responses.first['branch_id']);
      setState(() {
        _links = _records(responses.first['links']);
        _devices = _records(responses.last['devices'])
            .where(
              (device) =>
                  device['is_active'] == true &&
                  (branchId == null ||
                      attendanceRecordId(device['branch_id']) == branchId),
            )
            .toList();
        final available = _devices
            .map((device) => attendanceRecordId(device['id']))
            .toSet();
        _deviceIds.removeWhere((id) => !available.contains(id));
        _updateMethods();
      });
    } catch (error) {
      if (mounted) setState(() => _loadError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<AttendanceMember> _records(Object? raw) => (raw as List? ?? const [])
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .toList();

  List<String> _supported(AttendanceMember device) =>
      (device['modalities'] as List? ?? const [])
          .map((item) => item.toString())
          .toList();

  Iterable<AttendanceMember> get _selectedDevices => _devices.where(
    (device) => _deviceIds.contains(attendanceRecordId(device['id'])),
  );

  Set<String> get _availableMethods =>
      _selectedDevices.expand(_supported).toSet();

  void _updateMethods() {
    final available = _availableMethods;
    _methods.removeWhere((method) => !available.contains(method));
    if (_methods.isEmpty && available.isNotEmpty) {
      _methods.add(
        available.contains('fingerprint') ? 'fingerprint' : available.first,
      );
    }
  }

  bool get _canPrepare =>
      _deviceIds.isNotEmpty &&
      _selectedDevices.every(
        (device) => _supported(device).any(_methods.contains),
      );

  Future<void> _mutate(Future<void> Function() action) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await action();
      if (!mounted) return;
      widget.onChanged?.call();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _saveError = userFacingError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _changeLink(int linkId, {required bool revoke}) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmationDialog(
        title: revoke ? 'Revoke biometric access?' : 'Confirm enrollment?',
        message: revoke
            ? 'This member will no longer be able to check in using this terminal.'
            : 'Confirm only after the terminal has captured the member’s biometric or card.',
        confirmLabel: revoke ? 'Revoke access' : 'Confirm enrollment',
        isDestructive: revoke,
      ),
    );
    if (!mounted || accepted != true) return;
    await _mutate(
      () => revoke
          ? widget.repository.revokeBiometricEnrollment(linkId)
          : widget.repository.confirmBiometricEnrollment(linkId),
    );
  }

  String _status(Object? status) => switch (status) {
    'pending_capture' || 'pending' => 'Waiting for capture',
    'sync_pending' => 'Waiting for connector',
    'failed' || 'sync_failed' => 'Sync failed',
    'enrolled' => 'Enrolled',
    'revoked' => 'Revoked',
    _ => status?.toString().replaceAll('_', ' ') ?? 'Unknown',
  };

  Widget _link(AttendanceMember link) {
    final status = link['status'];
    final id = attendanceRecordId(link['id']);
    final instructions = link['device_instructions']?.toString();
    return MemberSheetPanel(
      title: link['device_name']?.toString() ?? 'Terminal',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          StatusBadge(label: _status(status)),
          if (link['external_user_id'] case final userId?)
            SelectableText('Device user ID $userId'),
          if (_supported(link).isNotEmpty) Text(_supported(link).join(', ')),
          if (link['sync_error'] case final error?)
            Text(
              error.toString(),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (status != 'enrolled' &&
              status != 'revoked' &&
              instructions != null)
            Text(instructions),
          if (id != null && status != 'revoked')
            Wrap(
              spacing: 8,
              children: [
                if (status == 'pending' || status == 'pending_capture')
                  OutlinedButton(
                    onPressed: _saving
                        ? null
                        : () => _changeLink(id, revoke: false),
                    child: const Text('Confirm capture'),
                  ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _changeLink(id, revoke: true),
                  child: const Text('Revoke access'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MemberTaskSheet(
    title: 'Member biometrics',
    busy: _saving,
    sections: [
      if (_loading)
        const LoadingState(label: 'Loading enrollment…')
      else if (_loadError case final error?)
        ErrorState(message: error, onRetry: _load)
      else ...[
        if (_links.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text('This member has no terminal enrollments yet.'),
          ),
        for (final link in _links) ...[_link(link), const SizedBox(height: 12)],
        MemberSheetPanel(
          title: 'Prepare enrollment',
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_devices.isEmpty)
                  const Text(
                    'No active terminals are available for this member’s branch.',
                  ),
                for (final device in _devices)
                  if (attendanceRecordId(device['id']) case final id?)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _deviceIds.contains(id),
                      title: Text(device['name']?.toString() ?? 'Terminal'),
                      subtitle: Text(device['branch_name']?.toString() ?? ''),
                      onChanged: _saving
                          ? null
                          : (selected) => setState(() {
                              if (selected == true) {
                                _deviceIds.add(id);
                              } else {
                                _deviceIds.remove(id);
                              }
                              _updateMethods();
                            }),
                    ),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final method in _availableMethods)
                      FilterChip(
                        label: Text(method),
                        selected: _methods.contains(method),
                        onSelected: _saving
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _methods.add(method);
                                } else {
                                  _methods.remove(method);
                                }
                              }),
                      ),
                  ],
                ),
                if (_deviceIds.isNotEmpty && !_canPrepare)
                  const Text(
                    'Choose a supported scan type for every selected terminal.',
                  ),
              ],
            ),
          ),
        ),
      ],
    ],
    footer: _loading || _loadError != null
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (_saveError case final error?)
                Semantics(liveRegion: true, child: Text(error)),
              GradientButton(
                label: 'Prepare enrollment',
                icon: Icons.fingerprint_rounded,
                expanded: true,
                loading: _saving,
                onPressed: _saving || !_canPrepare
                    ? null
                    : () => _mutate(
                        () =>
                            widget.repository.requestMemberBiometricEnrollment(
                              widget.memberId,
                              deviceIds: _deviceIds.toList(),
                              modalities: _methods.toList(),
                            ),
                      ),
              ),
              OutlinedButton(
                onPressed: _saving ? null : _load,
                child: const Text('Refresh enrollment status'),
              ),
            ],
          ),
  );
}
