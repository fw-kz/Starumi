import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/mouse_help.dart';

/// A button that fades under a finger, as plain buttons do on iOS.
class PressDim extends StatefulWidget {
  const PressDim({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  State<PressDim> createState() => _PressDimState();
}

class _PressDimState extends State<PressDim> {
  bool _pressed = false;

  void _set(bool pressed) {
    if (mounted && pressed != _pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: widget.onPressed != null,
        label: widget.label,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: MouseHelp(
          label: widget.label,
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _set(widget.onPressed != null),
          onTapCancel: () => _set(false),
          onTapUp: (_) => _set(false),
          onTap: widget.onPressed,
          child: AnimatedOpacity(
            opacity: _pressed ? 0.45 : 1,
            // At once under the finger, and slowly back.
            duration: Duration(milliseconds: _pressed ? 40 : 220),
            child: widget.child,
          ),
        ),
        ),
      );
}
