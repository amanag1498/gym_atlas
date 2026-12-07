import 'package:gym_flutter_core/india_time.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models/session_models.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

Future<bool?> showManualCheckInSheet(
  BuildContext context, {
  required AdminRepository repository,
  List<AttendanceMember>? branches,
  List<AttendanceMember>? members,
  int? fallbackGymId,
  Map<String, dynamic> prefill = const {},
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  isDismissible: false,
  enableDrag: false,
  builder: (_) => _ManualCheckInSheet(
    repository: repository,
    branches: branches,
    members: members,
    fallbackGymId: fallbackGymId,
    prefill: prefill,
  ),
);

class _ManualCheckInSheet extends StatefulWidget {
  const _ManualCheckInSheet({
    required this.repository,
    required this.branches,
    required this.members,
    required this.fallbackGymId,
    required this.prefill,
  });

  final AdminRepository repository;
  final List<AttendanceMember>? branches;
  final List<AttendanceMember>? members;
  final int? fallbackGymId;
  final Map<String, dynamic> prefill;

  @override
  State<_ManualCheckInSheet> createState() => _ManualCheckInSheetState();
}

class _ManualCheckInSheetState extends State<_ManualCheckInSheet> {
  List<AttendanceMember> _branches = const [];
  List<AttendanceMember> _members = const [];
  List<AttendanceMember> _branchMembers = const [];
  AttendanceMember? _member;
  int? _branchId;
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;
  DateTime? _checkIn;
  late final TextEditingController _notes;

  @override
  void initState() {
    super.initState();
    _checkIn = tryParseIndiaDate(
      widget.prefill['checked_in_at']?.toString() ?? '',
    );
    _notes = TextEditingController(text: widget.prefill['notes']?.toString());
    final branches = widget.branches;
    final members = widget.members;
    if (branches != null && members != null) {
      _setOptions(branches, members);
    } else {
      _loadOptions();
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  AttendanceMember? get _rosterMember {
    final member = widget.prefill['roster_member'];
    return member is AttendanceMember &&
            attendanceRecordId(member['id']) != null
        ? member
        : null;
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        widget.repository.fetchCollection('/gym/branches', perPage: 100),
        if (_rosterMember == null)
          widget.repository.fetchCollection('/gym/members', perPage: 100)
        else
          Future.value(
            PaginatedResponse(
              items: [_rosterMember!],
              currentPage: 1,
              lastPage: 1,
              total: 1,
            ),
          ),
      ]);
      if (!mounted) return;
      setState(() => _setOptions(results[0].items, results[1].items));
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = userFacingError(error);
      });
    }
  }

  void _setOptions(
    List<AttendanceMember> branches,
    List<AttendanceMember> members,
  ) {
    _branches = branches
        .where((branch) => attendanceRecordId(branch['id']) != null)
        .toList();
    _members = members;
    final preferredBranch =
        attendanceRecordId(widget.prefill['branch_id']) ??
        widget.repository.activeBranchId;
    _setBranch(
      _branches.any(
            (branch) => attendanceRecordId(branch['id']) == preferredBranch,
          )
          ? preferredBranch
          : attendanceRecordId(_branches.firstOrNull?['id']),
    );
    final initialMemberId = attendanceRecordId(widget.prefill['member_id']);
    if (initialMemberId != null) {
      _member = _branchMembers
          .where(
            (member) => attendanceRecordId(member['id']) == initialMemberId,
          )
          .firstOrNull;
    }
    _loading = false;
  }

  void _setBranch(int? id) {
    _branchId = id;
    _member = null;
    _saveError = null;
    _branchMembers = id == null
        ? const []
        : _members.where((member) {
            final branchId = attendanceRecordId(
              attendanceMemberProfile(member)['branch_id'] ??
                  member['branch_id'],
            );
            return branchId == null || branchId == id;
          }).toList();
  }

  Future<void> _pickCheckIn() async {
    final now = indiaNow();
    final initial = _checkIn ?? now;
    final date = await showDatePicker(
      currentDate: indiaToday(),
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 5, 12, 31),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    setState(
      () => _checkIn = indiaDateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _submit() async {
    final branch = _branches
        .where((branch) => attendanceRecordId(branch['id']) == _branchId)
        .firstOrNull;
    final memberId = attendanceRecordId(_member?['id']);
    if (_saving || branch == null || memberId == null) return;
    final gymId =
        attendanceRecordId(branch['gym_id']) ??
        widget.repository.activeGymId ??
        widget.fallbackGymId ??
        attendanceRecordId(widget.prefill['gym_id']);
    if (gymId == null) {
      setState(
        () => _saveError =
            'The selected branch has no gym. Choose another branch and try again.',
      );
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final checkIn = _checkIn;
    try {
      await widget.repository.manualAttendance({
        'gym_id': gymId,
        'branch_id': _branchId,
        'member_id': memberId,
        if (checkIn != null) 'checked_in_at': checkIn.toUtc().toIso8601String(),
        'notes': _notes.text.trim(),
        'source_device': 'flutter_admin_app',
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saveError = _manualCheckInError(error);
        _saving = false;
      });
    }
  }

  String _manualCheckInError(Object error) {
    if (error is DioException && error.response?.statusCode == 422) {
      final data = error.response?.data;
      if (data is Map) {
        final errors = data['errors'];
        if (errors is Map) {
          for (final messages in errors.values.whereType<List>()) {
            final message = messages.whereType<String>().firstOrNull?.trim();
            if (message != null && message.isNotEmpty) return message;
          }
        } else {
          final message = data['message'];
          if (message is String && message.trim().isNotEmpty) {
            return message.trim();
          }
        }
      }
    }
    return userFacingError(error);
  }

  Widget _branchField() {
    const decoration = InputDecoration(labelText: 'Branch');
    final selectedBranch = _branches
        .where((branch) => attendanceRecordId(branch['id']) == _branchId)
        .firstOrNull;
    if (_branches.length == 1 ||
        (_rosterMember != null && selectedBranch != null)) {
      return InputDecorator(
        decoration: decoration,
        child: Text(selectedBranch?['name']?.toString() ?? 'Branch'),
      );
    }
    return DropdownButtonFormField<int>(
      key: ValueKey(_branchId),
      initialValue: _branchId,
      isExpanded: true,
      decoration: decoration,
      items: [
        for (final branch in _branches)
          DropdownMenuItem(
            value: attendanceRecordId(branch['id']),
            child: Text(
              branch['name']?.toString() ?? 'Branch',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: _saving ? null : (value) => setState(() => _setBranch(value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (_loading) {
      content = const Center(
        child: LoadingState(label: 'Loading members and branches…'),
      );
    } else if (_loadError != null) {
      content = ListView(
        padding: const EdgeInsets.all(20),
        children: [ErrorState(message: _loadError!, onRetry: _loadOptions)],
      );
    } else if (_branches.isEmpty) {
      content = const Padding(
        padding: EdgeInsets.all(20),
        child: Text('No branches are available for manual check-in.'),
      );
    } else if (_member == null && _rosterMember != null) {
      content = ListView(
        padding: const EdgeInsets.all(20),
        children: [
          MemberSheetRecipient(member: _rosterMember!),
          const SizedBox(height: 16),
          const EmptyState(
            title: 'Member branch unavailable',
            message:
                'Switch to the member’s branch before recording attendance.',
            icon: Icons.storefront_outlined,
          ),
        ],
      );
    } else if (_member == null) {
      content = AttendanceMemberList(
        key: ValueKey(_branchId),
        members: _branchMembers,
        branchField: _branchField(),
        onSelected: (member) {
          FocusScope.of(context).unfocus();
          setState(() => _member = member);
        },
      );
    } else {
      final time = _checkIn;
      return MemberTaskSheet(
        title: 'Manual check-in',
        busy: _saving,
        sections: [
          if (_rosterMember != null)
            MemberSheetRecipient(member: _member!)
          else
            AttendanceMemberField(
              member: _member,
              onTap: _saving
                  ? null
                  : () => setState(() {
                      _member = null;
                      _saveError = null;
                    }),
            ),
          const SizedBox(height: 16),
          MemberSheetPanel(
            title: 'Check-in details',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                _branchField(),
                InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Check-in time',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                  ),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListTile(
                      enabled: !_saving,
                      onTap: _saving ? null : _pickCheckIn,
                      leading: const Icon(Icons.schedule_rounded),
                      title: Text(
                        time == null
                            ? 'Now'
                            : DateFormat.yMMMd().add_jm().format(time),
                      ),
                      trailing: time == null
                          ? null
                          : IconButton(
                              tooltip: 'Use current time',
                              onPressed: _saving
                                  ? null
                                  : () => setState(() => _checkIn = null),
                              icon: const Icon(Icons.close_rounded),
                            ),
                    ),
                  ),
                ),
                TextField(
                  controller: _notes,
                  enabled: !_saving,
                  minLines: 2,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                ),
              ],
            ),
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _saveError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
        footer: GradientButton(
          label: _saving ? 'Recording check-in…' : 'Record check-in',
          icon: Icons.how_to_reg_rounded,
          expanded: true,
          loading: _saving,
          onPressed: _saving ? null : _submit,
        ),
      );
    }
    return PopScope(
      canPop: !_saving,
      child: AttendanceSheetFrame(
        title: 'Manual check-in',
        busy: _saving,
        child: content,
      ),
    );
  }
}
