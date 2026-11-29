import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Descriptor for a single segment inside [KSegmented].
class KSegmentOption<T> {
  const KSegmentOption({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// 2–3 option mutually exclusive segmented control with a warm stone track and
/// a sliding soft-charcoal thumb (`AnimatedAlign` + [AppMotion.base]).
class KSegmented<T> extends StatelessWidget {
  const KSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.height = AppTokens.segmentedHeight,
  }) : assert(options.length >= 2, 'KSegmented requires at least 2 options');

  final List<KSegmentOption<T>> options;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    final rawIndex = options.indexWhere((o) => o.value == value);
    final selectedIndex = rawIndex < 0 ? 0 : rawIndex;
    final alignX = options.length <= 1
        ? 0.0
        : -1.0 + (2.0 * selectedIndex / (options.length - 1));

    return Container(
      height: height < AppTokens.touchMin ? AppTokens.touchMin : height,
      padding: const EdgeInsets.all(AppTokens.s4),
      decoration: BoxDecoration(
        color: AppTokens.stone,
        borderRadius: BorderRadius.circular(AppTokens.rStadium),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            alignment: Alignment(alignX, 0),
            duration: AppMotion.duration(context, AppMotion.base),
            curve: AppMotion.baseCurve,
            child: FractionallySizedBox(
              widthFactor: 1 / options.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTokens.ink,
                  borderRadius: BorderRadius.circular(AppTokens.rStadium),
                ),
              ),
            ),
          ),
          Row(
            children: options.map((option) {
              final selected = option.value == value;
              return Expanded(
                child: Semantics(
                  button: true,
                  selected: selected,
                  label: option.label,
                  child: Material(
                    type: MaterialType.transparency,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        if (option.value == value) return;
                        HapticFeedback.selectionClick();
                        onChanged(option.value);
                      },
                      customBorder: const StadiumBorder(),
                      splashColor: AppTokens.splashGold,
                      highlightColor: Colors.transparent,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.s8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (option.icon != null) ...[
                                Icon(
                                  option.icon,
                                  size: 16,
                                  color: selected
                                      ? AppTokens.canvas
                                      : AppTokens.inkSoft,
                                ),
                                const SizedBox(width: AppTokens.s6),
                              ],
                              Flexible(
                                child: AnimatedDefaultTextStyle(
                                  duration: AppMotion.duration(
                                    context,
                                    AppMotion.fast,
                                  ),
                                  curve: AppMotion.fastCurve,
                                  style: selected
                                      ? AppTokens.label.copyWith(
                                          color: AppTokens.canvas,
                                        )
                                      : AppTokens.pill.copyWith(
                                          color: AppTokens.inkSoft,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  child: Text(
                                    option.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
