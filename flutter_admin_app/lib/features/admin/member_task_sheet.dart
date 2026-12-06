import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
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
  const MemberSheetPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.stroke),
    ),
    child: child,
  );
}
