import 'package:flutter/material.dart';
import 'package:kazumi/utils/platform.dart';

/// What a mouse expects of a button: a hand over it, and after a moment what it
/// does in words.
class MouseHelp extends StatelessWidget {
  const MouseHelp({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => isDesktop
      ? Tooltip(
          message: label,
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 500),
          child: MouseRegion(cursor: SystemMouseCursors.click, child: child),
        )
      : child;
}
