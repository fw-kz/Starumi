import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

/// The turning spokes that iOS shows while something is on its way.
class LoadingIndicator extends StatelessWidget {
  const LoadingIndicator({
    super.key,
    this.size = 28,
    this.color,
    this.semanticsLabel = 'Loading',
  });

  final double size;
  final Color? color;
  final String semanticsLabel;

  /// The largest that iOS has.
  static const _largest = 37.0;

  @override
  Widget build(BuildContext context) => Semantics(
        label: semanticsLabel,
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: RepaintBoundary(
              child: CupertinoActivityIndicator(
                radius: size.clamp(1, _largest) / 2,
                color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
                animating: !MediaQuery.disableAnimationsOf(context),
              ),
            ),
          ),
        ),
      );
}
