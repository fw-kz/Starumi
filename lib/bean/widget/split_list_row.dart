import 'package:flutter/material.dart';

import 'package:kazumi/utils/theme.dart';

/// What is behind the card shows between its rows, as a hairline.
const double splitListRowGap = 0.7;
const double _outerRadius = SplitListGroup.radius;

/// Resting shape of a row, for surfaces that cannot be a [SplitListRow].
BorderRadius splitListRowRadius({required bool first, required bool last}) {
  return BorderRadius.vertical(
    top: Radius.circular(first ? _outerRadius : 0),
    bottom: Radius.circular(last ? _outerRadius : 0),
  );
}

/// One row of a card whose rows are built one by one, so that a long list stays
/// quick. [SplitListGroup] is for the short ones.
class SplitListRow extends StatelessWidget {
  const SplitListRow({
    super.key,
    required this.child,
    this.first = false,
    this.last = false,
    this.selected = false,
    this.color,
    this.onTap,
  });

  final Widget child;
  final bool first;
  final bool last;
  final bool selected;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListTileTheme(
      data: theme.listTileTheme.copyWith(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
        titleTextStyle:
            theme.textTheme.bodyLarge?.copyWith(color: colors.onSurface),
        subtitleTextStyle: theme.textTheme.bodySmall
            ?.copyWith(color: colors.onSurfaceVariant),
      ),
      child: Material(
        color: selected
            ? colors.secondaryContainer
            : color ?? colors.surfaceContainerLow,
        borderRadius: splitListRowRadius(first: first, last: last),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      ),
    );
  }
}

/// A row that knows whether it starts with an icon, so dividers can line up
/// with the text after it.
mixin GroupedRow on Widget {
  bool get hasLeading;
}

/// One solid card with thin dividers, as in Apple's Settings.
class SplitListGroup extends StatelessWidget {
  const SplitListGroup({super.key, required this.children});

  final List<Widget> children;

  static const radius = 26.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      child: ListTileTheme(
        data: theme.listTileTheme.copyWith(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
          titleTextStyle:
              theme.textTheme.bodyLarge?.copyWith(color: colors.onSurface),
          subtitleTextStyle: theme.textTheme.bodySmall
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0)
                Divider(
                  height: 0.5,
                  thickness: 0.5,
                  indent: switch (child) {
                    GroupedRow(hasLeading: true) => 58,
                    _ => 18,
                  },
                  endIndent: 18,
                  color: theme.brightness == Brightness.dark
                      ? AppDesign.divider
                      : colors.outlineVariant,
                ),
              child,
            ],
          ],
        ),
      ),
    );
  }
}
