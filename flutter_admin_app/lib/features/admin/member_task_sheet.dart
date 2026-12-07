import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/common_widgets.dart';
import 'attendance_member_picker.dart';

/// The shared layout for scrollable member workflows with one primary action.
class MemberTaskSheet extends StatelessWidget {
  const MemberTaskSheet({
    super.key,
    required this.title,
    required this.sections,
    this.footer,
    this.formKey,
    this.busy = false,
  });

  final String title;
  final List<Widget> sections;
  final Widget? footer;
  final GlobalKey<FormState>? formKey;
  final bool busy;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AttendanceSheetFrame(
      title: title,
      busy: busy,
      dividerColor: AppColors.stroke,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final pinned = footer != null && constraints.maxHeight >= 300;
          final fields = SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...sections,
                if (footer != null && !pinned) ...[
                  const SizedBox(height: 16),
                  footer!,
                ],
              ],
            ),
          );
          return Column(
            children: [
              Expanded(
                child: formKey == null
                    ? fields
                    : Form(key: formKey, child: fields),
              ),
              if (pinned) ...[
                const Divider(height: 1, color: AppColors.stroke),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: SizedBox(width: double.infinity, child: footer),
                ),
              ],
            ],
          );
        },
      ),
    ),
  );
}

class MemberSheetPanel extends StatelessWidget {
  const MemberSheetPanel({super.key, required this.child, this.title});

  final Widget child;
  final String? title;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.stroke),
    ),
    child: title == null
        ? child
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(title!, style: Theme.of(context).textTheme.titleMedium),
              child,
            ],
          ),
  );
}

/// Identifies the roster member an action applies to.
class MemberSheetRecipient extends StatelessWidget {
  const MemberSheetRecipient({super.key, required this.member, this.detail});

  final AttendanceMember member;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = attendanceMemberProfile(member);
    final name = member['name']?.toString() ?? 'Member';
    final status = (profile['membership_status'] ?? member['membership_status'])
        ?.toString()
        .trim();
    final contact = detail ?? member['email']?.toString();
    return MemberSheetPanel(
      child: Row(
        children: [
          AttendanceMemberAvatar(member: member, name: name),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(name, style: theme.textTheme.titleMedium),
                if (contact != null && contact.trim().isNotEmpty)
                  Text(contact, style: theme.textTheme.bodySmall),
                if (status != null && status.isNotEmpty)
                  StatusBadge(
                    label: status.replaceAll('_', ' '),
                    color: Color.lerp(
                      AppColors.statusColor(status),
                      theme.colorScheme.onSurface,
                      0.30,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
