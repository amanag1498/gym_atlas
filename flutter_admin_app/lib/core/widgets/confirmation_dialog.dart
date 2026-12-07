import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../user_facing_error.dart';

class ConfirmationDialog extends StatefulWidget {
  const ConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.isDestructive = false,
    this.icon,
    this.confirmAction,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final bool isDestructive;
  final IconData? icon;

  /// When supplied, the dialog stays open until the action completes.
  final Future<void> Function()? confirmAction;

  @override
  State<ConfirmationDialog> createState() => _ConfirmationDialogState();
}

class _ConfirmationDialogState extends State<ConfirmationDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _confirm() async {
    if (_busy) return;
    final action = widget.confirmAction;
    if (action == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = userFacingError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = widget.isDestructive ? colors.error : colors.primary;
    final foreground = widget.isDestructive ? colors.onError : colors.onPrimary;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        semanticLabel: widget.title,
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        constraints: const BoxConstraints(maxWidth: 420),
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: AppColors.stroke),
        ),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            ExcludeSemantics(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    widget.icon ??
                        (widget.isDestructive
                            ? Icons.warning_amber_rounded
                            : Icons.help_outline_rounded),
                    color: accent,
                    size: 22,
                  ),
                ),
              ),
            ),
            Text(widget.title, style: theme.textTheme.titleLarge),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Text(widget.message, style: theme.textTheme.bodyMedium),
            if (_busy)
              const LinearProgressIndicator(
                semanticsLabel: 'Completing action',
              ),
            if (_error case final error?)
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.error,
                  ),
                ),
              ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.end,
        actionsOverflowAlignment: OverflowBarAlignment.end,
        actionsOverflowButtonSpacing: 8,
        actions: [
          OutlinedButton(
            autofocus: true,
            style: OutlinedButton.styleFrom(
              shape: shape,
              minimumSize: const Size(0, 48),
              side: const BorderSide(color: AppColors.strokeStrong),
            ),
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              shape: shape,
              minimumSize: const Size(0, 48),
              backgroundColor: accent,
              foregroundColor: foreground,
            ),
            onPressed: _busy ? null : _confirm,
            child: Text(widget.confirmLabel, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
