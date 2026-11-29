import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Pure white editorial card lifted off the warm ivory canvas by [AppTokens.elev1]
/// with zero borders.
///
/// Never nest a [KCard] inside another [KCard]; use a warm stone tint or spacing
/// for internal sub-groups.
class KCard extends StatefulWidget {
  const KCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppTokens.s16),
    this.radius = AppTokens.rCard,
    this.color = AppTokens.surface,
    this.shadows = AppTokens.elev1,
    this.onTap,
    this.semanticLabel,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color color;
  final List<BoxShadow> shadows;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final Clip clipBehavior;

  @override
  State<KCard> createState() => _KCardState();
}

class _KCardState extends State<KCard> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (widget.onTap == null || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(widget.radius);
    final reduced = AppMotion.isReduced(context);
    final effectiveScale = (_pressed && widget.onTap != null && !reduced)
        ? AppMotion.pressScale
        : 1.0;

    Widget card = DecoratedBox(
      decoration: BoxDecoration(
        color: widget.color,
        borderRadius: borderRadius,
        boxShadow: widget.shadows,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        clipBehavior: widget.clipBehavior,
        child: widget.onTap == null
            ? Padding(padding: widget.padding, child: widget.child)
            : Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  borderRadius: borderRadius,
                  splashColor: AppTokens.splashGold,
                  highlightColor: Colors.transparent,
                  child: Padding(padding: widget.padding, child: widget.child),
                ),
              ),
      ),
    );

    if (widget.onTap != null) {
      card = Listener(
        onPointerDown: (_) => _setPressed(true),
        onPointerUp: (_) => _setPressed(false),
        onPointerCancel: (_) => _setPressed(false),
        child: AnimatedScale(
          scale: effectiveScale,
          duration: AppMotion.duration(context, AppMotion.press),
          curve: AppMotion.pressCurve,
          child: card,
        ),
      );
    }

    if (widget.semanticLabel != null) {
      card = Semantics(
        label: widget.semanticLabel,
        button: widget.onTap != null,
        child: card,
      );
    }

    return card;
  }
}
