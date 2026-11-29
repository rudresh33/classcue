import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Visual hierarchy variants for [KButton].
enum KButtonVariant { primary, secondary, text, softDanger, danger }

/// Stadium-shaped tactile CTA button with press-scale feedback, fixed-width
/// loading spinner swap, and warm stone disabled state (never a faded ink fill).
class KButton extends StatefulWidget {
  const KButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = KButtonVariant.primary,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = AppTokens.buttonHeight,
    this.foregroundColor,
  });

  const KButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = AppTokens.buttonHeight,
  }) : variant = KButtonVariant.primary,
       foregroundColor = null;

  const KButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = AppTokens.buttonHeight,
  }) : variant = KButtonVariant.secondary,
       foregroundColor = null;

  const KButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppTokens.touchMin,
    this.foregroundColor,
  }) : variant = KButtonVariant.text;

  const KButton.softDanger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = AppTokens.buttonHeight,
  }) : variant = KButtonVariant.softDanger,
       foregroundColor = null;

  const KButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = true,
    this.height = AppTokens.buttonHeight,
  }) : variant = KButtonVariant.danger,
       foregroundColor = null;

  final String label;
  final VoidCallback? onPressed;
  final KButtonVariant variant;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final double height;
  final Color? foregroundColor;

  @override
  State<KButton> createState() => _KButtonState();
}

class _KButtonState extends State<KButton> {
  bool _pressed = false;

  bool get _isInteractive => widget.onPressed != null && !widget.loading;
  bool get _isDisabled => widget.onPressed == null && !widget.loading;

  ({Color bg, Color fg}) _resolvePalette() {
    if (_isDisabled) {
      if (widget.variant == KButtonVariant.text) {
        return (bg: Colors.transparent, fg: AppTokens.inkSoft);
      }
      return (bg: AppTokens.stone, fg: AppTokens.inkSoft);
    }

    switch (widget.variant) {
      case KButtonVariant.primary:
        return (bg: AppTokens.ink, fg: AppTokens.canvas);
      case KButtonVariant.secondary:
        return (bg: AppTokens.stone, fg: AppTokens.ink);
      case KButtonVariant.text:
        return (
          bg: Colors.transparent,
          fg: widget.foregroundColor ?? AppTokens.ink,
        );
      case KButtonVariant.softDanger:
        return (bg: AppTokens.dangerWash, fg: AppTokens.danger);
      case KButtonVariant.danger:
        return (bg: AppTokens.danger, fg: AppTokens.surface);
    }
  }

  void _handleTap() {
    if (!_isInteractive) return;
    if (widget.variant == KButtonVariant.primary ||
        widget.variant == KButtonVariant.danger) {
      HapticFeedback.lightImpact();
    }
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final palette = _resolvePalette();
    final reduced = AppMotion.isReduced(context);
    final effectiveScale = (_pressed && _isInteractive && !reduced)
        ? AppMotion.pressScale
        : 1.0;

    final labelRow = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: 18, color: palette.fg),
          const SizedBox(width: AppTokens.s8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.button.copyWith(color: palette.fg),
          ),
        ),
      ],
    );

    final content = Stack(
      alignment: Alignment.center,
      children: [
        // Keeps the button width fixed during loading spinner swaps.
        Visibility(
          visible: !widget.loading,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: labelRow,
        ),
        AnimatedSwitcher(
          duration: AppMotion.duration(context, AppMotion.spinnerSwap),
          switchInCurve: AppMotion.fastCurve,
          switchOutCurve: AppMotion.exitCurve,
          child: widget.loading
              ? SizedBox(
                  key: const ValueKey('k_btn_spinner'),
                  width: AppTokens.spinnerSize,
                  height: AppTokens.spinnerSize,
                  child: CircularProgressIndicator(
                    strokeWidth: AppTokens.spinnerStroke,
                    color: palette.fg,
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('k_btn_idle')),
        ),
      ],
    );

    final button = Semantics(
      button: true,
      enabled: _isInteractive,
      label: widget.label,
      child: Listener(
        onPointerDown: _isInteractive
            ? (_) => setState(() => _pressed = true)
            : null,
        onPointerUp: _isInteractive
            ? (_) => setState(() => _pressed = false)
            : null,
        onPointerCancel: _isInteractive
            ? (_) => setState(() => _pressed = false)
            : null,
        child: AnimatedScale(
          scale: effectiveScale,
          duration: AppMotion.duration(context, AppMotion.press),
          curve: AppMotion.pressCurve,
          child: AnimatedContainer(
            duration: AppMotion.duration(context, AppMotion.fast),
            curve: AppMotion.fastCurve,
            constraints: BoxConstraints(
              minHeight: widget.height < AppTokens.touchMin
                  ? AppTokens.touchMin
                  : widget.height,
              minWidth: widget.expand ? double.infinity : AppTokens.touchMin,
            ),
            decoration: ShapeDecoration(
              color: palette.bg,
              shape: const StadiumBorder(),
            ),
            child: Material(
              type: MaterialType.transparency,
              shape: const StadiumBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _isInteractive ? _handleTap : null,
                customBorder: const StadiumBorder(),
                splashColor: AppTokens.splashGold,
                highlightColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s20,
                    vertical: AppTokens.s12,
                  ),
                  child: Center(
                    widthFactor: widget.expand ? null : 1,
                    child: content,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return IgnorePointer(ignoring: widget.loading, child: button);
  }
}
