import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import 'brand_mark.dart';

/// One-shot branded startup overlay mounted via `MaterialApp.router(builder:)`.
///
/// Renders [child] underneath an ivory KYUJUSAN 93 splash overlay driven by a
/// single [AnimationController] with deterministic frame-driven intervals. Automatically
/// disables itself in widget tests unless [enabled] is explicitly `true`.
class BrandSplashGate extends StatefulWidget {
  const BrandSplashGate({super.key, required this.child, this.enabled});

  final Widget child;

  /// Optional override for testing. When `null`, resolves at runtime to `false`
  /// under `TestWidgetsFlutterBinding` and `true` in live app sessions.
  final bool? enabled;

  @override
  State<BrandSplashGate> createState() => _BrandSplashGateState();

  /// Resets the process-wide one-shot flag for dedicated splash tests.
  static void resetPlayedFlagForTesting() {
    _BrandSplashGateState._hasPlayed = false;
  }
}

class _BrandSplashGateState extends State<BrandSplashGate>
    with SingleTickerProviderStateMixin {
  static bool _hasPlayed = false;

  AnimationController? _controller;
  late Animation<double> _lockupOpacity;
  late Animation<double> _lockupScale;
  late Animation<double> _wordmarkProgress;
  late Animation<double> _overlayOpacity;

  bool _showSplash = false;
  bool _started = false;
  bool _fadingOut = false;
  bool _reducedMotion = false;

  bool get _resolvedEnabled =>
      widget.enabled ??
      !WidgetsBinding.instance.runtimeType.toString().contains(
        'TestWidgetsFlutterBinding',
      );

  @override
  void initState() {
    super.initState();
    _showSplash = _resolvedEnabled && !_hasPlayed;
    if (_showSplash) {
      _hasPlayed = true;
      _controller =
          AnimationController(vsync: this, duration: AppMotion.splashTotal)
            ..addListener(_onTick)
            ..addStatusListener(_onStatus);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_showSplash || _started) return;
    _started = true;

    final controller = _controller!;
    _reducedMotion = AppMotion.isReduced(context);
    BrandMark.precacheBrandAssets(context);

    if (_reducedMotion) {
      controller.duration = AppMotion.splashReducedTotal;
      _lockupOpacity = const AlwaysStoppedAnimation<double>(1);
      _lockupScale = const AlwaysStoppedAnimation<double>(1);
      _wordmarkProgress = const AlwaysStoppedAnimation<double>(1);
      _overlayOpacity = Tween<double>(begin: 1, end: 0).animate(
        CurvedAnimation(
          parent: controller,
          curve: const Interval(
            AppMotion.splashReducedFadeStart,
            1,
            curve: Curves.linear,
          ),
        ),
      );
    } else {
      final lockupCurve = CurvedAnimation(
        parent: controller,
        curve: const Interval(
          AppMotion.splashLockupStart,
          AppMotion.splashLockupEnd,
          curve: AppMotion.baseCurve,
        ),
      );
      _lockupOpacity = Tween<double>(begin: 0, end: 1).animate(lockupCurve);
      _lockupScale = Tween<double>(
        begin: AppMotion.enterScaleStart,
        end: 1,
      ).animate(lockupCurve);

      _wordmarkProgress = CurvedAnimation(
        parent: controller,
        curve: const Interval(
          AppMotion.splashWordmarkStart,
          AppMotion.splashWordmarkEnd,
          curve: AppMotion.baseCurve,
        ),
      );

      _overlayOpacity = Tween<double>(begin: 1, end: 0).animate(
        CurvedAnimation(
          parent: controller,
          curve: const Interval(
            AppMotion.splashFadeOutStart,
            AppMotion.splashFadeOutEnd,
            curve: AppMotion.exitCurve,
          ),
        ),
      );
    }

    controller.forward();
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null || _fadingOut) return;
    final fadeStart = _reducedMotion
        ? AppMotion.splashReducedFadeStart
        : AppMotion.splashFadeOutStart;
    if (controller.value >= fadeStart) {
      setState(() => _fadingOut = true);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _showSplash = false);
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.removeStatusListener(_onStatus);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showSplash) {
      return widget.child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        IgnorePointer(
          ignoring: _fadingOut,
          child: FadeTransition(
            opacity: _overlayOpacity,
            child: Material(
              color: AppTokens.canvas,
              child: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FadeTransition(
                        opacity: _lockupOpacity,
                        child: ScaleTransition(
                          scale: _lockupScale,
                          child: const BrandMark.lockup(
                            AppTokens.splashLockupWidth,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppTokens.s16),
                      FadeTransition(
                        opacity: _wordmarkProgress,
                        child: AnimatedBuilder(
                          animation: _wordmarkProgress,
                          builder: (context, child) {
                            return Transform.translate(
                              offset: Offset(
                                0,
                                AppMotion.enterRisePx *
                                    (1 - _wordmarkProgress.value),
                              ),
                              child: child,
                            );
                          },
                          child: const Text(
                            'ClassCue',
                            style: AppTokens.display,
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
      ],
    );
  }
}
