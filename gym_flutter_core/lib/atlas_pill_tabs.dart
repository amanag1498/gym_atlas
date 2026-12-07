import 'package:flutter/material.dart';

class AtlasPillTabBar extends StatelessWidget {
  const AtlasPillTabBar({
    super.key,
    required this.children,
    required this.surface,
    required this.borderColor,
    this.expand = false,
  });

  final List<AtlasPillTab> children;
  final Color surface;
  final Color borderColor;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (expand &&
              constraints.maxWidth >= 304 &&
              MediaQuery.textScalerOf(context).scale(12) <= 14) {
            return Row(
              children: [for (final tab in children) Expanded(child: tab)],
            );
          }
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: children),
          );
        },
      ),
    );
  }
}

class AtlasPillTab extends StatelessWidget {
  const AtlasPillTab({
    super.key,
    required this.label,
    this.icon,
    required this.active,
    required this.onTap,
    required this.activeColor,
    required this.activeBorderColor,
    required this.inactiveColor,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final bool active;
  final VoidCallback onTap;
  final Color activeColor;
  final Color activeBorderColor;
  final Color inactiveColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final foreground = active ? Colors.white : inactiveColor;
    return Semantics(
      button: true,
      selected: active,
      label: '$label tab',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ExcludeSemantics(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              constraints: const BoxConstraints(minHeight: 48),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 5 : 13,
                vertical: 11,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: active ? activeColor : Colors.transparent,
                border: Border.all(
                  color: active ? activeBorderColor : Colors.transparent,
                  width: 1.5,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 18, color: foreground),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: icon == null ? TextAlign.center : null,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: foreground,
                        fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
