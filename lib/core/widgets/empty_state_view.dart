import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Editorial empty/info placeholder view.
///
/// 88px warm goldWash circle + goldDeep icon, serif [AppTokens.emptyTitle],
/// 14px [AppTokens.bodySmall] (max 280px wide), optional action button,
/// shifted up 24px and entering with fade + scale 0.96 -> 1.0 ([AppMotion.base]).
class EmptyStateView extends StatefulWidget {
  const EmptyStateView({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? action;

  @override
  State<EmptyStateView> createState() => _EmptyStateViewState();
}

class _EmptyStateViewState extends State<EmptyStateView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: AppMotion.base);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.baseCurve,
    );
    _opacity = Tween<double>(begin: 0, end: 1).animate(curved);
    _scale = Tween<double>(
      begin: AppMotion.enterScaleStart,
      end: 1,
    ).animate(curved);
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
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppTokens.s24,
          AppTokens.s24,
          AppTokens.s24,
          AppTokens.s24 + AppTokens.emptyShiftUp,
        ),
        child: FadeTransition(
          opacity: _opacity,
          child: ScaleTransition(
            scale: _scale,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: AppTokens.emptyCircleSize,
                  height: AppTokens.emptyCircleSize,
                  decoration: const BoxDecoration(
                    color: AppTokens.goldWash,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    widget.icon,
                    size: AppTokens.emptyIconSize,
                    color: AppTokens.goldDeep,
                  ),
                ),
                const SizedBox(height: AppTokens.s20),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppTokens.emptyMaxTextWidth,
                  ),
                  child: Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    style: AppTokens.emptyTitle,
                  ),
                ),
                const SizedBox(height: AppTokens.s8),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppTokens.emptyMaxTextWidth,
                  ),
                  child: Text(
                    widget.subtitle,
                    textAlign: TextAlign.center,
                    style: AppTokens.bodySmall,
                  ),
                ),
                if (widget.action != null) ...[
                  const SizedBox(height: AppTokens.s20),
                  widget.action!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
