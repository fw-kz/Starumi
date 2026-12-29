// Adapted from m3e_core 1.1.2's M3EBottomSheet (MIT).
// Copyright (c) 2026 Mudit Purohit. See licenses/m3e_core.txt.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/utils/platform.dart';

BoxConstraints _adaptiveBottomSheetConstraints(
  BuildContext context, {
  required double maxHeightFactor,
  required double compactLandscapeMaxHeightFactor,
}) {
  final size = MediaQuery.sizeOf(context);
  final isLandscape = size.width > size.height;
  final useFullWidth = !isLandscape && size.width < 600;
  final maxWidth =
      useFullWidth ? size.width : math.min(size.width * 0.72, 640.0);
  final useExpandedLandscapeHeight = isLandscape && size.height < 600;
  final maxHeight = size.height *
      (useExpandedLandscapeHeight
          ? compactLandscapeMaxHeightFactor
          : maxHeightFactor);

  return BoxConstraints(
    maxWidth: maxWidth,
    maxHeight: maxHeight,
  );
}

const ShapeBorder _materialSheetShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
);

/// Fast off the edge and soft at the end, as the system's own sheets move.
const _sheetCurve = Cubic(0.32, 0.72, 0, 1);
final _sheetMotion = AnimationStyle(
  duration: const Duration(milliseconds: 420),
  reverseDuration: const Duration(milliseconds: 300),
  curve: _sheetCurve,
  reverseCurve: _sheetCurve.flipped,
);

ModalBottomSheetRoute<T> adaptiveBottomSheetRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxHeightFactor = 0.75,
  double compactLandscapeMaxHeightFactor = 0.9,
  bool enableDrag = true,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
  Color? color,
  Color? barrierColor,
  bool coversBottom = false,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final localizations = MaterialLocalizations.of(context);
  return ModalBottomSheetRoute<T>(
    builder: (context) => _MaterialSheetSurface(
      showDragHandle: enableDrag,
      color: color,
      coversBottom: coversBottom,
      child: Builder(builder: builder),
    ),
    capturedThemes: InheritedTheme.capture(
      from: context,
      to: navigator.context,
    ),
    isScrollControlled: true,
    barrierLabel: localizations.scrimLabel,
    barrierOnTapHint:
        localizations.scrimOnTapHint(localizations.bottomSheetLabel),
    // A single surface owns the handle and background to avoid a second cap.
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    clipBehavior: Clip.none,
    constraints: _adaptiveBottomSheetConstraints(
      context,
      maxHeightFactor: maxHeightFactor,
      compactLandscapeMaxHeightFactor: compactLandscapeMaxHeightFactor,
    ),
    modalBarrierColor: barrierColor ??
        Theme.of(context).bottomSheetTheme.modalBarrierColor,
    enableDrag: enableDrag,
    showDragHandle: false,
    useSafeArea: true,
    settings: routeSettings,
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : _sheetMotion,
  );
}

Future<T?> showAdaptiveBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxHeightFactor = 0.75,
  double compactLandscapeMaxHeightFactor = 0.9,
  bool enableDrag = true,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
  Color? color,
  Color? barrierColor,
  bool coversBottom = false,
}) {
  if (isDesktop) {
    return _showInMiddle<T>(
      context: context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      color: color,
      barrierColor: barrierColor,
      maxHeightFactor: maxHeightFactor,
    );
  }
  return Navigator.of(context, rootNavigator: useRootNavigator).push<T>(
    adaptiveBottomSheetRoute<T>(
      context: context,
      builder: builder,
      maxHeightFactor: maxHeightFactor,
      compactLandscapeMaxHeightFactor: compactLandscapeMaxHeightFactor,
      enableDrag: enableDrag,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      color: color,
      barrierColor: barrierColor,
      coversBottom: coversBottom,
    ),
  );
}

/// A sheet comes from where the thumb is. In a window it is a panel in the
/// middle instead, which Esc or a click beside it closes.
Future<T?> _showInMiddle<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  required bool useRootNavigator,
  required RouteSettings? routeSettings,
  required Color? color,
  required Color? barrierColor,
  required double maxHeightFactor,
}) {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final still = MediaQuery.disableAnimationsOf(context);
  return navigator.push<T>(RawDialogRoute<T>(
    settings: routeSettings,
    barrierLabel: MaterialLocalizations.of(context).scrimLabel,
    barrierColor: barrierColor ?? const Color(0x80000000),
    transitionDuration: Duration(milliseconds: still ? 0 : 220),
    pageBuilder: (context, _, _) => themes.wrap(
      SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(context).height * maxHeightFactor,
            ),
            child: _MaterialSheetSurface(
              showDragHandle: false,
              color: color,
              coversBottom: false,
              shape: _panelShape,
              child: Builder(builder: builder),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (_, animation, _, child) {
      final shown = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: shown,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(shown),
          child: child,
        ),
      );
    },
  ));
}

const ShapeBorder _panelShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(26)),
  side: BorderSide(color: Color(0x1FFFFFFF), width: 0.7),
);

class _MaterialSheetSurface extends StatelessWidget {
  const _MaterialSheetSurface({
    required this.showDragHandle,
    required this.color,
    required this.coversBottom,
    this.shape = _materialSheetShape,
    required this.child,
  });

  final ShapeBorder shape;

  final bool showDragHandle;

  /// The page's own background when null.
  final Color? color;

  /// Whether the content goes on under the bar at the bottom of the screen. It
  /// then leaves room for it at its end.
  final bool coversBottom;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: color ?? colors.surface,
      elevation: 0,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(
          scaffoldBackgroundColor: Colors.transparent,
        ),
        child: SafeArea(
          top: false,
          bottom: !coversBottom,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle)
                Semantics(
                  label: MaterialLocalizations.of(context)
                      .modalBarrierDismissLabel,
                  onDismiss: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 7, bottom: 14),
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 5,
                        decoration: BoxDecoration(
                          color:
                              colors.onSurfaceVariant.withValues(alpha: 0.5),
                          borderRadius: BorderRadius.circular(2.5),
                        ),
                      ),
                    ),
                  ),
                )
              else
                const SizedBox(height: 16),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}
