import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Tactile stadium choice/filter pill with a 40px visual body inside a 48px
/// accessible touch target.
class KPill extends StatelessWidget {
  const KPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showCheck = false,
    this.icon,
    this.enabled = true,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool showCheck;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppTokens.ink : AppTokens.stone;
    final fg = !enabled
        ? AppTokens.inkSoft
        : selected
        ? AppTokens.canvas
        : AppTokens.ink;

    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled && onTap != null,
      label: label,
      child: InkWell(
        onTap: (enabled && onTap != null)
            ? () {
                HapticFeedback.selectionClick();
                onTap!();
              }
            : null,
        customBorder: const StadiumBorder(),
        splashColor: AppTokens.splashGold,
        highlightColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppTokens.touchMin,
            minWidth: AppTokens.touchMin,
          ),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: AppMotion.duration(context, AppMotion.fast),
              curve: AppMotion.fastCurve,
              height: AppTokens.pillVisualHeight,
              padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
              decoration: ShapeDecoration(
                color: bg,
                shape: const StadiumBorder(),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (showCheck && selected) ...[
                    Icon(Icons.check_rounded, size: 16, color: fg),
                    const SizedBox(width: AppTokens.s6),
                  ] else if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: AppTokens.s6),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: selected
                        ? AppTokens.label.copyWith(color: fg)
                        : AppTokens.pill.copyWith(color: fg),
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

/// Group of [KPill] options for 4+ choices or multi-select filters, rendered
/// either as a wrapping grid or a horizontally scrollable strip.
class KPillGroup<T> extends StatelessWidget {
  const KPillGroup({
    super.key,
    required this.items,
    required this.itemLabel,
    required this.selectedValues,
    required this.onToggle,
    this.multiSelect = false,
    this.scrollable = false,
    this.spacing = AppTokens.s8,
    this.runSpacing = AppTokens.s4,
    this.padding = EdgeInsets.zero,
    this.itemIcon,
  });

  final List<T> items;
  final String Function(T item) itemLabel;
  final IconData? Function(T item)? itemIcon;
  final Set<T> selectedValues;
  final ValueChanged<T> onToggle;
  final bool multiSelect;
  final bool scrollable;
  final double spacing;
  final double runSpacing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final pills = items.map((item) {
      final isSelected = selectedValues.contains(item);
      return KPill(
        label: itemLabel(item),
        selected: isSelected,
        showCheck: multiSelect,
        icon: itemIcon?.call(item),
        onTap: () => onToggle(item),
      );
    }).toList();

    if (scrollable) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: Row(
          children: [
            for (var i = 0; i < pills.length; i++) ...[
              if (i > 0) SizedBox(width: spacing),
              pills[i],
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: padding,
      child: Wrap(spacing: spacing, runSpacing: runSpacing, children: pills),
    );
  }
}
