import 'package:flutter/material.dart';

class AccountPageScaffold extends StatelessWidget {
  const AccountPageScaffold({
    super.key,
    required this.title,
    required this.children,
    this.closeLabel,
    this.footer,
    this.busy = false,
  });

  final String title;
  final List<Widget> children;
  final String? closeLabel;
  final Widget? footer;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: colors.surfaceContainerLowest,
        appBar: AppBar(
          title: Text(title),
          backgroundColor: colors.surface,
          leading: Navigator.of(context).canPop()
              ? IconButton(
                  tooltip:
                      closeLabel ??
                      MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: busy ? null : () => Navigator.maybePop(context),
                  icon: const Icon(Icons.arrow_back_rounded),
                )
              : null,
        ),
        body: SafeArea(
          top: false,
          bottom: footer == null,
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 20,
                        children: children,
                      ),
                    ),
                  ),
                ),
              ),
              if (footer != null)
                Material(
                  color: colors.surface,
                  child: SafeArea(
                    top: false,
                    child: Center(
                      heightFactor: 1,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 672),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        width: double.infinity,
                        child: footer,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountSection extends StatelessWidget {
  const AccountSection({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (title case final title?)
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: colors.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index != 0)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: colors.outlineVariant,
                  ),
                child,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class AccountRow extends StatelessWidget {
  const AccountRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.onTap,
    this.trailing,
    this.destructive = false,
    this.external = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool destructive;
  final bool external;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = destructive ? colors.error : colors.primary;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      minTileHeight: 60,
      minLeadingWidth: 36,
      horizontalTitleGap: 12,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, size: 20, color: accent),
      ),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: destructive ? colors.error : colors.onSurface,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : Icon(
                  external
                      ? Icons.open_in_new_rounded
                      : Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.onSurfaceVariant,
                )),
      onTap: onTap,
    );
  }
}

class AccountIdentity extends StatelessWidget {
  const AccountIdentity({
    super.key,
    required this.name,
    this.email,
    this.avatarUrl,
    this.onView,
  });

  final String name;
  final String? email;
  final String? avatarUrl;
  final VoidCallback? onView;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final initials = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first.toUpperCase())
        .join();
    final image = avatarUrl != null && avatarUrl!.startsWith('https://')
        ? NetworkImage(avatarUrl!)
        : null;
    return AccountSection(
      children: [
        InkWell(
          onTap: onView,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                  foregroundImage: image,
                  onForegroundImageError: image == null ? null : (_, _) {},
                  child: Text(initials.isEmpty ? '?' : initials),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(name, style: theme.textTheme.titleMedium),
                      if (email?.trim().isNotEmpty == true)
                        Text(
                          email!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onView != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      'View',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colors.primary,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Future<bool> confirmAccountAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String cancel = 'Cancel',
  bool destructive = false,
}) async {
  return await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final colors = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            title: Text(title),
            content: Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(cancel),
              ),
              FilledButton(
                style: destructive
                    ? FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError,
                      )
                    : null,
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(confirm),
              ),
            ],
          );
        },
      ) ??
      false;
}
