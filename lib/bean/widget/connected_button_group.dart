import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The segmented control of iOS: a capsule in which a lighter one slides to
/// what is chosen.
class ConnectedButtonGroup<T> extends StatelessWidget {
  const ConnectedButtonGroup({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.expanded = true,
    this.color,
  });

  final List<ButtonSegment<T>> segments;
  final T? selected;

  /// Null disables the group.
  final ValueChanged<T>? onSelected;
  final bool expanded;

  /// What the capsule is made of.
  final Color? color;

  static const _inset = 3.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final height = math.max(
        36.0, MediaQuery.textScalerOf(context).scale(18) + 16);
    final chosen = segments.indexWhere((segment) => segment.value == selected);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final at = segments.length < 2
        ? 0.0
        : (-1 + 2 * chosen / (segments.length - 1)) * (rtl ? -1 : 1);
    final group = Container(
      height: height,
      padding: const EdgeInsets.all(_inset),
      decoration: ShapeDecoration(
        color: color ?? colors.onSurface.withValues(alpha: dark ? 0.12 : 0.07),
        shape: const StadiumBorder(),
      ),
      child: Stack(
        children: [
          if (chosen >= 0)
            Positioned.fill(
              child: AnimatedAlign(
                alignment: Alignment(at, 0),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                child: FractionallySizedBox(
                  widthFactor: 1 / segments.length,
                  heightFactor: 1,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: dark ? const Color(0x3DFFFFFF) : Colors.white,
                      shape: const StadiumBorder(),
                      shadows: dark
                          ? null
                          : const [
                              BoxShadow(
                                  color: Color(0x1F000000),
                                  blurRadius: 8,
                                  offset: Offset(0, 2)),
                            ],
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: Row(
              children: [
                for (final (index, segment) in segments.indexed)
                  Expanded(
                    child: _Segment(
                      segment: segment,
                      isChosen: index == chosen,
                      onPressed: onSelected == null || !segment.enabled
                          ? null
                          : () {
                              if (index != chosen) {
                                HapticFeedback.selectionClick();
                              }
                              onSelected!(segment.value);
                            },
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (expanded) return group;
    // Every segment is as wide as the widest one.
    return Stack(
      children: [
        ExcludeSemantics(
          child: Visibility(
            visible: false,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: IntrinsicWidth(
              child: Row(
                children: [
                  for (final segment in segments)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: segment.label == null ? 14 : 16),
                        child: _SegmentLabel(segment: segment, isChosen: true),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned.fill(child: Center(child: group)),
        SizedBox(height: height),
      ],
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    required this.segment,
    required this.isChosen,
    required this.onPressed,
  });

  final ButtonSegment<Object?> segment;
  final bool isChosen;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: isChosen,
        enabled: onPressed != null,
        inMutuallyExclusiveGroup: true,
        label: segment.tooltip,
        onTap: onPressed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Opacity(
            opacity: onPressed == null && !isChosen ? 0.4 : 1,
            child: Center(
              child: _SegmentLabel(segment: segment, isChosen: isChosen),
            ),
          ),
        ),
      );
}

class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel({required this.segment, required this.isChosen});

  final ButtonSegment<Object?> segment;
  final bool isChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconTheme.merge(
      data: IconThemeData(size: 18, color: theme.colorScheme.onSurface),
      child: DefaultTextStyle.merge(
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: theme.textTheme.labelMedium?.copyWith(
          fontSize: 14,
          color: theme.colorScheme.onSurface,
          fontWeight: isChosen ? FontWeight.w600 : FontWeight.w500,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            ?segment.icon,
            if (segment.label case final label?) Flexible(child: label),
          ],
        ),
      ),
    );
  }
}
