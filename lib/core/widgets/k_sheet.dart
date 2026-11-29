import 'package:material_ui/material_ui.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';

/// Opens a tactile warm-ivory modal bottom sheet with consistent top radius
/// (r28), drag handle, dark scrim, motion tokens, keyboard + Android 3-button /
/// gesture SafeArea clearance, and an optional sticky bottom action bar.
Future<T?> showKSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String? title,
  String? subtitle,
  Widget? headerTrailing,
  WidgetBuilder? bottomActionBar,
  double maxHeightFactor = 0.9,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useRootNavigator = false,
  EdgeInsetsGeometry contentPadding = const EdgeInsets.fromLTRB(
    AppTokens.screenPadding,
    AppTokens.s8,
    AppTokens.screenPadding,
    AppTokens.s16,
  ),
  bool scrollable = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useRootNavigator: useRootNavigator,
    backgroundColor: AppTokens.tint,
    barrierColor: AppTokens.scrim,
    elevation: 0,
    sheetAnimationStyle: AppMotion.sheetAnimationStyle(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTokens.rSheetTop),
      ),
    ),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      final maxHeight = media.size.height * maxHeightFactor;
      final keyboardInset = media.viewInsets.bottom;

      Widget body = builder(sheetContext);
      if (scrollable) {
        body = Flexible(
          child: SingleChildScrollView(padding: contentPadding, child: body),
        );
      } else {
        body = Flexible(
          child: Padding(padding: contentPadding, child: body),
        );
      }

      return AnimatedPadding(
        duration: AppMotion.duration(sheetContext, AppMotion.fast),
        curve: AppMotion.fastCurve,
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SafeArea(
            top: false,
            minimum: bottomActionBar == null
                ? const EdgeInsets.only(bottom: AppTokens.s16)
                : EdgeInsets.zero,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppTokens.s12),
                Center(
                  child: Container(
                    width: AppTokens.dragHandleWidth,
                    height: AppTokens.dragHandleHeight,
                    decoration: BoxDecoration(
                      color: AppTokens.borderStrong,
                      borderRadius: BorderRadius.circular(AppTokens.rStadium),
                    ),
                  ),
                ),
                if (title != null || headerTrailing != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenPadding,
                      AppTokens.s16,
                      AppTokens.s12,
                      AppTokens.s8,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (title != null)
                                Text(title, style: AppTokens.emptyTitle),
                              if (subtitle != null && subtitle.isNotEmpty) ...[
                                const SizedBox(height: AppTokens.s4),
                                Text(subtitle, style: AppTokens.meta),
                              ],
                            ],
                          ),
                        ),
                        if (headerTrailing != null)
                          headerTrailing
                        else
                          IconButton(
                            tooltip: 'Close',
                            onPressed: () => Navigator.of(sheetContext).pop(),
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppTokens.inkSoft,
                            ),
                          ),
                      ],
                    ),
                  )
                else
                  const SizedBox(height: AppTokens.s8),
                body,
                if (bottomActionBar != null)
                  Container(
                    decoration: const BoxDecoration(
                      color: AppTokens.tint,
                      border: Border(
                        top: BorderSide(
                          color: AppTokens.hairline,
                          width: AppTokens.hairlineWidth,
                        ),
                      ),
                    ),
                    padding: const EdgeInsets.fromLTRB(
                      AppTokens.screenPadding,
                      AppTokens.s12,
                      AppTokens.screenPadding,
                      AppTokens.s16,
                    ),
                    child: bottomActionBar(sheetContext),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Floating charcoal snackbar with champagne gold action that clears the
/// floating navigation dock (`dockHeight + 24px`).
void showKSnack(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  bool isError = false,
  Duration? duration,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: isError ? AppTokens.danger : AppTokens.ink,
      behavior: SnackBarBehavior.floating,
      elevation: 4,
      duration: duration ?? AppMotion.snackDuration,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.rSnack),
      ),
      margin: const EdgeInsets.fromLTRB(
        AppTokens.s16,
        0,
        AppTokens.s16,
        AppTokens.snackBottomMargin,
      ),
      content: Text(
        message,
        style: AppTokens.meta.copyWith(color: AppTokens.canvas),
      ),
      action: actionLabel != null && onAction != null
          ? SnackBarAction(
              label: actionLabel,
              textColor: AppTokens.gold,
              onPressed: onAction,
            )
          : null,
    ),
  );
}
