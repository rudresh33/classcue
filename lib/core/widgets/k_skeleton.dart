import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import 'k_card.dart';

/// Shared single-controller shimmer scope (1.2s loop) for skeleton placeholders.
///
/// Automatically pauses when `MediaQuery.disableAnimationsOf(context)` is true.
class KSkeletonScope extends StatefulWidget {
  const KSkeletonScope({super.key, required this.child});

  final Widget child;

  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_SkeletonInherited>()
        ?.animation;
  }

  @override
  State<KSkeletonScope> createState() => _KSkeletonScopeState();
}

class _KSkeletonScopeState extends State<KSkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.shimmer);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (AppMotion.isReduced(context)) {
      if (_controller.isAnimating) _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SkeletonInherited(animation: _controller, child: widget.child);
  }
}

class _SkeletonInherited extends InheritedWidget {
  const _SkeletonInherited({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_SkeletonInherited oldWidget) =>
      animation != oldWidget.animation;
}

/// Warm stone shimmer block shaped like real text lines, avatars, or chips.
class KSkeleton extends StatefulWidget {
  const KSkeleton({
    super.key,
    this.width,
    required this.height,
    this.radius = AppTokens.s8,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  State<KSkeleton> createState() => _KSkeletonState();
}

class _KSkeletonState extends State<KSkeleton>
    with SingleTickerProviderStateMixin {
  AnimationController? _localController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shared = KSkeletonScope.maybeOf(context);
    if (shared != null) {
      _localController?.dispose();
      _localController = null;
      return;
    }
    _localController ??= AnimationController(
      vsync: this,
      duration: AppMotion.shimmer,
    );
    if (AppMotion.isReduced(context)) {
      if (_localController!.isAnimating) _localController!.stop();
      _localController!.value = 0.5;
    } else if (!_localController!.isAnimating) {
      _localController!.repeat();
    }
  }

  @override
  void dispose() {
    _localController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = AppMotion.isReduced(context);
    final shape = widget.circle ? BoxShape.circle : BoxShape.rectangle;
    final borderRadius = widget.circle
        ? null
        : BorderRadius.circular(widget.radius);

    if (reduced) {
      return Container(
        width: widget.circle ? widget.height : widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppTokens.stone,
          shape: shape,
          borderRadius: borderRadius,
        ),
      );
    }

    final driver = KSkeletonScope.maybeOf(context) ?? _localController;
    if (driver == null) {
      return Container(
        width: widget.circle ? widget.height : widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppTokens.stone,
          shape: shape,
          borderRadius: borderRadius,
        ),
      );
    }

    return AnimatedBuilder(
      animation: driver,
      builder: (context, _) {
        final slide = -1.5 + (driver.value * 3.0);
        return Container(
          width: widget.circle ? widget.height : widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            shape: shape,
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment(slide - 0.7, 0),
              end: Alignment(slide + 0.7, 0),
              colors: const [AppTokens.stone, AppTokens.tint, AppTokens.stone],
            ),
          ),
        );
      },
    );
  }
}

/// Skeleton placeholder shaped like a [KCard] lecture or poll card.
class KSkeletonCard extends StatelessWidget {
  const KSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    return const KCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              KSkeleton(width: 150, height: 12),
              Spacer(),
              KSkeleton(width: 64, height: 22, radius: AppTokens.rStadium),
            ],
          ),
          SizedBox(height: AppTokens.s12),
          KSkeleton(width: double.infinity, height: 18),
          SizedBox(height: AppTokens.s8),
          KSkeleton(width: 190, height: 14),
          SizedBox(height: AppTokens.s12),
          Row(
            children: [
              KSkeleton(width: 72, height: 24, radius: AppTokens.rStadium),
              SizedBox(width: AppTokens.s8),
              KSkeleton(width: 96, height: 24, radius: AppTokens.rStadium),
            ],
          ),
        ],
      ),
    );
  }
}

/// Skeleton placeholder shaped like a user directory or notification row.
class KSkeletonRow extends StatelessWidget {
  const KSkeletonRow({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: AppTokens.s8),
      child: Row(
        children: [
          KSkeleton(height: 36, circle: true),
          SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                KSkeleton(width: 150, height: 15),
                SizedBox(height: AppTokens.s6),
                KSkeleton(width: 200, height: 12),
              ],
            ),
          ),
          SizedBox(width: AppTokens.s12),
          KSkeleton(width: 60, height: 24, radius: AppTokens.rStadium),
        ],
      ),
    );
  }
}

/// Skeleton placeholder shaped like a 2x2 admin maintenance stat card.
class KSkeletonStatTile extends StatelessWidget {
  const KSkeletonStatTile({super.key});

  @override
  Widget build(BuildContext context) {
    return const KCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          KSkeleton(width: 56, height: 28),
          SizedBox(height: AppTokens.s8),
          KSkeleton(width: 100, height: 13),
        ],
      ),
    );
  }
}
