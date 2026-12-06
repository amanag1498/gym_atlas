import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_radii.dart';
import '../theme/app_spacing.dart';

class PremiumCard extends StatefulWidget {
  const PremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.onTap,
    this.glowColor,
    this.borderRadius,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? glowColor;
  final double? borderRadius;

  @override
  State<PremiumCard> createState() => _PremiumCardState();
}

class _PremiumCardState extends State<PremiumCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null;
    final radius = widget.borderRadius ?? AppRadii.lg;
    final glow = widget.glowColor ?? AppColors.primary;

    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(
        0,
        interactive && _hovered ? -3.0 : 0.0,
        0,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.96),
            AppColors.surfaceSoft,
          ],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: interactive && _hovered
              ? AppColors.strokeStrong
              : AppColors.stroke.withValues(alpha: 0.78),
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: AppColors.shadow.withValues(
              alpha: interactive && _hovered ? 0.12 : 0.08,
            ),
            blurRadius: interactive && _hovered ? 24 : 16,
            offset: Offset(0, interactive && _hovered ? 14 : 10),
          ),
          BoxShadow(
            color: glow.withValues(alpha: interactive && _hovered ? 0.08 : 0.03),
            blurRadius: interactive && _hovered ? 20 : 10,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppColors.cardHighlight.withValues(
                  alpha: interactive && _hovered ? 0.22 : 0.10,
                ),
                Colors.transparent,
              ],
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );

    final animatedCard = AnimatedScale(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
      scale: _pressed ? 0.988 : 1,
      child: card,
    );

    if (!interactive) {
      return animatedCard;
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) => setState(() => _pressed = value),
          borderRadius: BorderRadius.circular(radius),
          child: animatedCard,
        ),
      ),
    );
  }
}
