import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/user_facing_error.dart';
import '../../core/widgets/common_widgets.dart';
import 'admin_repository.dart';
import 'attendance_member_picker.dart';
import 'member_task_sheet.dart';

Future<bool> showMemberTrainerSheet(
  BuildContext context, {
  required AdminRepository repository,
  required int memberId,
  required Map<String, dynamic> member,
  required Map<String, dynamic> profile,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    enableDrag: false,
    isDismissible: false,
    backgroundColor: Theme.of(context).colorScheme.surface,
    clipBehavior: Clip.antiAlias,
    builder: (_) => _MemberTrainerSheet(
      repository: repository,
      memberId: memberId,
      member: member,
      profile: profile,
    ),
  );
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Trainer assignment updated.')),
    );
  }
  return saved == true;
}

class _MemberTrainerSheet extends StatefulWidget {
  const _MemberTrainerSheet({
    required this.repository,
    required this.memberId,
    required this.member,
    required this.profile,
  });

  final AdminRepository repository;
  final int memberId;
  final Map<String, dynamic> member;
  final Map<String, dynamic> profile;

  @override
  State<_MemberTrainerSheet> createState() => _MemberTrainerSheetState();
}

class _MemberTrainerSheetState extends State<_MemberTrainerSheet> {
  late final _current = attendanceRecordId(
    widget.profile['assigned_trainer_user_id'],
  );
  late int? _selected = _current;
  late var _request = _load();
  String _query = '';
  String? _error;
  bool _saving = false;

  Future<List<Map<String, dynamic>>> _load() async {
    final branch = attendanceRecordId(widget.profile['branch_id']);
    final page = await widget.repository.fetchCollection(
      '/gym/trainers',
      perPage: 100,
      queryParameters: {
        if (branch != null) 'branch_id': branch,
        'status': 'active',
      },
    );
    return page.items;
  }

  Future<void> _save() async {
    if (_saving || _selected == _current) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.repository.assignMemberTrainer(
        widget.memberId,
        assignedTrainerUserId: _selected,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = userFacingError(error);
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _request,
      builder: (context, snapshot) {
        final ready =
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError;
        final trainers = (snapshot.data ?? const []).where((trainer) {
          final contact = '${trainer['name'] ?? ''} ${trainer['email'] ?? ''}'
              .toLowerCase();
          return attendanceRecordId(trainer['id']) != null &&
              contact.contains(_query);
        }).toList();
        return MemberTaskSheet(
          title: 'Assign trainer',
          busy: _saving,
          sections: [
            MemberSheetRecipient(member: widget.member),
            const SizedBox(height: 16),
            if (snapshot.connectionState != ConnectionState.done)
              const LoadingState(label: 'Loading trainers…')
            else if (snapshot.hasError)
              ErrorState(
                message: userFacingError(snapshot.error!),
                onRetry: () {
                  final request = _load();
                  setState(() {
                    _request = request;
                  });
                },
              )
            else ...[
              Text(
                'Available trainers',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              TextField(
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Search trainers',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
              const SizedBox(height: 8),
              if (_current != null)
                _option(
                  null,
                  'No trainer assigned',
                  const Icon(Icons.person_off_outlined),
                ),
              for (final trainer in trainers)
                _option(
                  attendanceRecordId(trainer['id']),
                  trainer['name']?.toString() ?? 'Trainer',
                  AttendanceMemberAvatar(
                    member: {
                      ...trainer,
                      'avatar':
                          (trainer['trainer_profile']
                              as Map?)?['profile_photo_url'] ??
                          trainer['avatar'],
                    },
                    name: trainer['name']?.toString() ?? 'Trainer',
                  ),
                  detail:
                      (trainer['trainer_profile'] as Map?)?['specialization']
                          ?.toString(),
                ),
              if (trainers.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _query.isEmpty
                        ? 'No active trainers available.'
                        : 'No matching trainers.',
                  ),
                ),
            ],
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
          footer: ready
              ? GradientButton(
                  label: _saving ? 'Saving…' : 'Save assignment',
                  icon: Icons.check_rounded,
                  expanded: true,
                  loading: _saving,
                  onPressed: _saving || _selected == _current ? null : _save,
                )
              : null,
        );
      },
    );
  }

  Widget _option(int? id, String label, Widget leading, {String? detail}) {
    final colors = Theme.of(context).colorScheme;
    final selected = _selected == id;
    final current = id != null && _current == id;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: selected
            ? Color.alphaBlend(
                colors.primary.withValues(alpha: 0.06),
                colors.surface,
              )
            : colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected
                ? colors.primary.withValues(alpha: 0.4)
                : AppColors.stroke,
          ),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          selected: selected,
          leading: leading,
          title: Text(label),
          subtitle: current
              ? const Text('Currently assigned')
              : (detail == null || detail.trim().isEmpty ? null : Text(detail)),
          trailing: Icon(
            selected ? Icons.check_circle_rounded : Icons.radio_button_off,
          ),
          onTap: _saving ? null : () => setState(() => _selected = id),
        ),
      ),
    );
  }
}
