import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/common_widgets.dart';

typedef AttendanceMember = Map<String, dynamic>;

int? attendanceRecordId(Object? value) => int.tryParse(value?.toString() ?? '');

Map<dynamic, dynamic> attendanceMemberProfile(AttendanceMember member) =>
    member['member_profile'] as Map? ?? const {};

Future<AttendanceMember?> showAttendanceMemberPicker(
  BuildContext context, {
  required List<AttendanceMember> members,
  int? selectedId,
  bool allowAll = false,
}) => showModalBottomSheet<AttendanceMember>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  builder: (context) => AttendanceSheetFrame(
    title: 'Select member',
    child: AttendanceMemberList(
      members: members,
      selectedId: selectedId,
      allowAll: allowAll,
      onSelected: (member) => Navigator.pop(context, member),
    ),
  ),
);

Future<Set<int>?> showAttendanceMultiMemberPicker(
  BuildContext context, {
  required List<AttendanceMember> members,
  Set<int> selectedIds = const {},
  String title = 'Select members',
}) {
  final draft = Set<int>.from(selectedIds);
  return showModalBottomSheet<Set<int>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (sheetContext) => StatefulBuilder(
      builder: (context, setSheetState) => AttendanceSheetFrame(
        title: title,
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: [
              Expanded(
                child: AttendanceMemberList(
                  members: members,
                  selectedIds: draft,
                  onSelected: (member) {
                    final id = attendanceRecordId(member['id']);
                    if (id == null) return;
                    setSheetState(() {
                      if (!draft.add(id)) draft.remove(id);
                    });
                  },
                ),
              ),
              if (constraints.maxHeight >= 140) ...[
                const Divider(height: 1, color: AppColors.stroke),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Row(
                    children: [
                      if (draft.isNotEmpty) ...[
                        TextButton(
                          onPressed: () => setSheetState(draft.clear),
                          child: const Text('Clear'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: GradientButton(
                          label: draft.isEmpty
                              ? 'Done'
                              : (draft.length == 1
                                    ? 'Use 1 member'
                                    : 'Use ${draft.length} members'),
                          icon: Icons.check_rounded,
                          expanded: true,
                          onPressed: () => Navigator.pop(sheetContext, draft),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class AttendanceSheetFrame extends StatelessWidget {
  const AttendanceSheetFrame({
    super.key,
    required this.title,
    required this.child,
    this.busy = false,
    this.dividerColor,
  });

  final String title;
  final Widget child;
  final bool busy;
  final Color? dividerColor;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: 0.94,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close ${title.toLowerCase()}',
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color:
                  dividerColor ??
                  Theme.of(
                    context,
                  ).colorScheme.outlineVariant.withValues(alpha: 0.55),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

class AttendanceMemberList extends StatefulWidget {
  const AttendanceMemberList({
    super.key,
    required this.members,
    required this.onSelected,
    this.selectedId,
    this.allowAll = false,
    this.branchField,
    this.selectedIds,
    this.assignedIds = const {},
    this.enabled = true,
  });

  final List<AttendanceMember> members;
  final ValueChanged<AttendanceMember> onSelected;
  final int? selectedId;
  final bool allowAll;
  final Widget? branchField;
  final Set<int>? selectedIds;
  final Set<int> assignedIds;
  final bool enabled;

  @override
  State<AttendanceMemberList> createState() => _AttendanceMemberListState();
}

class _AttendanceMemberListState extends State<AttendanceMemberList> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late List<AttendanceMember> _members;

  @override
  void initState() {
    super.initState();
    _sortMembers();
  }

  @override
  void didUpdateWidget(covariant AttendanceMemberList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.members != widget.members) _sortMembers();
  }

  void _sortMembers() {
    _members =
        widget.members
            .where((member) => attendanceRecordId(member['id']) != null)
            .toList()
          ..sort(
            (a, b) => _name(a).toLowerCase().compareTo(_name(b).toLowerCase()),
          );
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _searchChanged() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final terms = query.split(RegExp(r'\s+'));
    final digits = query.replaceAll(RegExp(r'\D'), '');
    final phoneQuery =
        digits.isNotEmpty && RegExp(r'^[\d+ ().-]+$').hasMatch(query);
    final matches = query.isEmpty
        ? _members
        : _members.where((member) {
            final phone = member['phone']?.toString() ?? '';
            if (phoneQuery &&
                phone.replaceAll(RegExp(r'\D'), '').contains(digits)) {
              return true;
            }
            final identity =
                '${_name(member)} ${member['email'] ?? ''} $phone #${member['id']}'
                    .toLowerCase();
            return terms.every((term) => identity.contains(term));
          }).toList();
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.branchField != null) ...[
                  widget.branchField!,
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _search,
                  onChanged: (_) => _searchChanged(),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: 'Search members',
                    hintText: 'Name, email, phone or member ID',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear member search',
                            onPressed: () {
                              _search.clear();
                              _searchChanged();
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
                if (widget.allowAll)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.groups_outlined),
                    title: const Text('All members'),
                    selected: widget.selectedId == null,
                    onTap: () => widget.onSelected(const {}),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      matches.isEmpty
                          ? (query.isEmpty
                                ? 'No members available'
                                : 'No matching members')
                          : '${matches.length} ${matches.length == 1 ? 'member' : 'members'}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          sliver: SliverList.builder(
            itemCount: matches.length,
            itemBuilder: (context, index) {
              final member = matches[index];
              final id = attendanceRecordId(member['id']);
              final assigned = widget.assignedIds.contains(id);
              final selectedIds = widget.selectedIds;
              final selected = selectedIds == null
                  ? id == widget.selectedId
                  : selectedIds.contains(id);
              return AttendanceMemberTile(
                key: ValueKey(member['id']),
                member: member,
                selected: selected,
                onTap: assigned || !widget.enabled
                    ? null
                    : () => widget.onSelected(member),
                trailing: assigned
                    ? const Text('Assigned')
                    : selectedIds == null
                    ? null
                    : Icon(
                        selected
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : null,
                      ),
              );
            },
          ),
        ),
      ],
    );
  }
}

String _name(AttendanceMember member) =>
    member['name']?.toString() ?? 'Member #${member['id']}';

class AttendanceMemberTile extends StatelessWidget {
  const AttendanceMemberTile({
    super.key,
    required this.member,
    this.selected = false,
    this.onTap,
    this.trailing,
  });

  final AttendanceMember member;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final profile = attendanceMemberProfile(member);
    final rawStatus =
        (profile['membership_status'] ?? member['membership_status'])
            ?.toString()
            .trim()
            .toLowerCase()
            .replaceAll('_', ' ');
    final status = rawStatus == null || rawStatus.isEmpty
        ? 'Status unavailable'
        : '${rawStatus[0].toUpperCase()}${rawStatus.substring(1)}';
    final name = _name(member);
    final identity = [
      for (final field in ['phone', 'email'])
        if (member[field]?.toString().trim().isNotEmpty == true)
          member[field].toString().trim(),
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      selected: selected,
      selectedColor: colors.onSurface,
      selectedTileColor: colors.primary.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      leading: AttendanceMemberAvatar(member: member, name: name),
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            identity.isEmpty ? '#${member['id']}' : identity,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Icon(
                Icons.circle,
                size: 8,
                color: rawStatus == null
                    ? colors.outline
                    : AppColors.statusColor(rawStatus),
              ),
              const SizedBox(width: 6),
              Flexible(child: Text(status, style: theme.textTheme.labelMedium)),
            ],
          ),
        ],
      ),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.chevron_right_rounded,
                )),
    );
  }
}

class AttendanceMemberAvatar extends StatelessWidget {
  const AttendanceMemberAvatar({
    super.key,
    required this.member,
    required this.name,
  });

  final AttendanceMember member;
  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final avatar = member['avatar']?.toString().trim() ?? '';
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first)
        .join()
        .toUpperCase();
    final fallback = ColoredBox(
      color: colors.secondaryContainer,
      child: Center(
        child: initials.isEmpty
            ? Icon(
                Icons.person_outline_rounded,
                color: colors.onSecondaryContainer,
              )
            : Text(
                initials,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.onSecondaryContainer,
                ),
              ),
      ),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: 40,
          child: avatar.isEmpty
              ? fallback
              : Image.network(
                  avatar,
                  fit: BoxFit.cover,
                  cacheWidth: (40 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
                  frameBuilder: (_, child, frame, _) =>
                      frame == null ? fallback : child,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

class AttendanceMemberField extends StatelessWidget {
  const AttendanceMemberField({
    super.key,
    required this.member,
    required this.onTap,
    this.placeholder = 'Select member',
    this.errorText,
  });

  final AttendanceMember? member;
  final VoidCallback? onTap;
  final String placeholder;
  final String? errorText;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: 'Member',
      errorText: errorText,
      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: member == null
          ? ListTile(
              enabled: onTap != null,
              onTap: onTap,
              leading: const Icon(Icons.person_outline_rounded),
              title: Text(placeholder),
              trailing: const Icon(Icons.chevron_right_rounded),
            )
          : AttendanceMemberTile(member: member!, onTap: onTap),
    ),
  );
}

class AttendanceMultiMemberField extends StatelessWidget {
  const AttendanceMultiMemberField({
    super.key,
    required this.selectedMembers,
    required this.onTap,
    this.label = 'Members',
    this.placeholder = 'Select members',
    this.errorText,
  });

  final List<AttendanceMember> selectedMembers;
  final VoidCallback? onTap;
  final String label;
  final String placeholder;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        errorText: errorText,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: selectedMembers.isEmpty
            ? ListTile(
                enabled: onTap != null,
                onTap: onTap,
                leading: const Icon(Icons.person_outline_rounded),
                title: Text(placeholder),
                trailing: const Icon(Icons.chevron_right_rounded),
              )
            : selectedMembers.length == 1
            ? AttendanceMemberTile(member: selectedMembers.first, onTap: onTap)
            : ListTile(
                enabled: onTap != null,
                onTap: onTap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: CircleAvatar(
                  radius: 20,
                  backgroundColor: colors.secondaryContainer,
                  foregroundColor: colors.onSecondaryContainer,
                  child: Text(
                    '${selectedMembers.length}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: colors.onSecondaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                title: Text('${selectedMembers.length} members selected'),
                subtitle: Text(
                  selectedMembers.map(_name).join(', '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
      ),
    );
  }
}
