import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Tactile press-scale wrapper scaling down to [scale] (default 0.97) on press
/// using [AppMotion.press] and optional haptic feedback.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.onTap,
    this.enabled = true,
    this.scale = AppMotion.pressScale,
    this.lightHaptic = false,
    this.selectionHaptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool enabled;
  final double scale;
  final bool lightHaptic;
  final bool selectionHaptic;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  bool get _interactive => widget.enabled && widget.onTap != null;

  void _setPressed(bool value) {
    if (!_interactive || _pressed == value) return;
    setState(() => _pressed = value);
  }

  void _handleTap() {
    if (!_interactive) return;
    if (widget.lightHaptic) {
      HapticFeedback.lightImpact();
    } else if (widget.selectionHaptic) {
      HapticFeedback.selectionClick();
    }
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.isReduced(context);
    final effectiveScale = (_pressed && !reduced) ? widget.scale : 1.0;

    return Listener(
      onPointerDown: _interactive ? (_) => _setPressed(true) : null,
      onPointerUp: _interactive ? (_) => _setPressed(false) : null,
      onPointerCancel: _interactive ? (_) => _setPressed(false) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _interactive ? _handleTap : null,
        child: AnimatedScale(
          scale: effectiveScale,
          duration: AppMotion.duration(context, AppMotion.press),
          curve: AppMotion.pressCurve,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Provides a single shared [AnimationController] for a group of [StaggerIn]
/// children so lists animate once on mount with 40ms steps across the first 6
/// items only.
class StaggerScope extends StatefulWidget {
  const StaggerScope({super.key, required this.child});

  final Widget child;

  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_StaggerInherited>()
        ?.animation;
  }

  @override
  State<StaggerScope> createState() => _StaggerScopeState();
}

class _StaggerScopeState extends State<StaggerScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotion.staggerGroupTotal,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (AppMotion.isReduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _StaggerInherited(animation: _controller, child: widget.child);
  }
}

class _StaggerInherited extends InheritedWidget {
  const _StaggerInherited({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_StaggerInherited oldWidget) =>
      animation != oldWidget.animation;
}

/// Fades and rises [child] by 12px on first entry using a single controller and
/// an [Interval] computed from [index].
///
/// Items beyond [AppMotion.staggerMaxItems] (6) or when animations are disabled
/// render immediately without animation.
class StaggerIn extends StatefulWidget {
  const StaggerIn({
    super.key,
    required this.index,
    required this.child,
    this.animation,
  });

  final int index;
  final Widget child;

  /// Optional external shared animation (otherwise inherits from [StaggerScope]
  /// or uses a local single controller).
  final Animation<double>? animation;

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _localController;
  bool _startedLocal = false;

  bool get _shouldAnimate => widget.index < AppMotion.staggerMaxItems;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_shouldAnimate) return;
    final parent = widget.animation ?? StaggerScope.maybeOf(context);
    if (parent != null) return;

    _localController ??= AnimationController(
      vsync: this,
      duration: AppMotion.staggerGroupTotal,
    );
    if (!_startedLocal) {
      _startedLocal = true;
      if (AppMotion.isReduced(context)) {
        _localController!.value = 1;
      } else {
        _localController!.forward();
      }
    }
  }

  @override
  void dispose() {
    _localController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_shouldAnimate || AppMotion.isReduced(context)) {
      return widget.child;
    }

    final driver =
        widget.animation ?? StaggerScope.maybeOf(context) ?? _localController;
    if (driver == null) {
      return widget.child;
    }

    final totalMs = AppMotion.staggerGroupTotal.inMilliseconds;
    final startMs = widget.index * AppMotion.staggerStep.inMilliseconds;
    final endMs = (startMs + AppMotion.base.inMilliseconds).clamp(0, totalMs);
    final progress = CurvedAnimation(
      parent: driver,
      curve: Interval(
        startMs / totalMs,
        endMs / totalMs,
        curve: AppMotion.baseCurve,
      ),
    );

    return FadeTransition(
      opacity: progress,
      child: AnimatedBuilder(
        animation: progress,
        builder: (context, child) {
          return Transform.translate(
            offset: Offset(0, AppMotion.enterRisePx * (1 - progress.value)),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Editorial 1px gold rule fading out on both sides with a 5px gold dot in the
/// centre, echoing the KYUJUSAN 93 crest lockup.
class BrandDivider extends StatelessWidget {
  const BrandDivider({
    super.key,
    this.verticalPadding = AppTokens.s16,
    this.maxWidth = 220,
  });

  final double verticalPadding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppTokens.gold.withValues(alpha: 0),
                        AppTokens.gold.withValues(alpha: 0.8),
                      ],
                    ),
                  ),
                ),
              ),
              Container(
                width: AppTokens.dividerDotSize,
                height: AppTokens.dividerDotSize,
                margin: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
                decoration: const BoxDecoration(
                  color: AppTokens.gold,
                  shape: BoxShape.circle,
                ),
              ),
              Expanded(
                child: Container(
                  height: 1,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppTokens.gold.withValues(alpha: 0.8),
                        AppTokens.gold.withValues(alpha: 0),
                      ],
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
