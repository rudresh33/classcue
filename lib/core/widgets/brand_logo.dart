import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// Refined KYUJUSAN 93 crest emblem framed on pure white with delicate warm border.
/// Let the logo carry the gold; let the application carry the warmth.
class BrandLogo extends StatelessWidget {
  const BrandLogo({
    super.key,
    this.size = 64,
    this.borderRadius = 16,
    this.padding = 4,
    this.showShadow = false,
  });

  final double size;
  final double borderRadius;
  final double padding;
  final bool showShadow;

  static const String assetPath = 'assets/images/kyujusan_logo.png';

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(padding),
      decoration: BoxDecoration(
        color: AppTheme.pureWhite,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: showShadow
              ? AppTheme.champagneGoldBorder
              : AppTheme.cardBorder,
        ),
        boxShadow: showShadow
            ? const [
                BoxShadow(
                  color: Color(0x14242321),
                  blurRadius: 14,
                  offset: Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(
          borderRadius > 5 ? borderRadius - 3 : 2,
        ),
        child: Image.asset(
          assetPath,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'KYUJUSAN 93 emblem',
          errorBuilder: (_, _, _) => Center(
            child: Text(
              '93',
              style: TextStyle(
                fontSize: size * 0.36,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
                letterSpacing: -0.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
