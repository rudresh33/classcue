import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// KYUJUSAN 93 brand marks with crisp device-pixel-ratio `cacheWidth` decoding
/// and graceful fallback rendering.
///
/// Rules:
/// - Use [BrandMark.emblem] for anything <= 96px (app bar 28, profile 44, login 72).
/// - Use [BrandMark.lockup] only when >= 200px wide (startup splash).
class BrandMark extends StatelessWidget {
  const BrandMark.emblem(double size, {super.key, this.blendOnIvory = false})
    : _assetPath = emblemAsset,
      _width = size,
      _height = size,
      _isLockup = false;

  const BrandMark.lockup(double width, {super.key, this.blendOnIvory = false})
    : _assetPath = lockupAsset,
      _width = width,
      _height = width,
      _isLockup = true;

  static const String emblemAsset = 'assets/brand/kyujusan_emblem.png';
  static const String lockupAsset = 'assets/brand/kyujusan_lockup.png';

  final String _assetPath;
  final double _width;
  final double _height;
  final bool _isLockup;

  /// Optional multiply blend for white-backed assets on ivory.
  /// Both bundled brand PNGs are RGBA-transparent, so defaults to `false`.
  final bool blendOnIvory;

  /// Warms the image cache for splash & chrome brand assets without blocking UI.
  static Future<void> precacheBrandAssets(BuildContext context) async {
    try {
      await Future.wait([
        precacheImage(const AssetImage(emblemAsset), context),
        precacheImage(const AssetImage(lockupAsset), context),
      ]);
    } catch (_) {
      // Non-fatal in headless or test environments without bundled assets.
    }
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodedWidth = (_width * dpr).round().clamp(1, 2048);

    return SizedBox(
      width: _width,
      height: _height,
      child: Image.asset(
        _assetPath,
        width: _width,
        height: _height,
        cacheWidth: decodedWidth,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        color: blendOnIvory ? AppTokens.canvas : null,
        colorBlendMode: blendOnIvory ? BlendMode.multiply : null,
        semanticLabel: _isLockup ? 'KYUJUSAN 93' : 'KYUJUSAN 93 emblem',
        errorBuilder: (_, _, _) => _FallbackMark(isLockup: _isLockup),
      ),
    );
  }
}

class _FallbackMark extends StatelessWidget {
  const _FallbackMark({required this.isLockup});

  final bool isLockup;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('93', style: AppTokens.display),
            if (isLockup) ...[
              const SizedBox(height: AppTokens.s4),
              const Text('KYUJUSAN', style: AppTokens.eyebrow),
            ],
          ],
        ),
      ),
    );
  }
}
