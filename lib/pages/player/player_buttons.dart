import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/glass.dart';
import 'package:kazumi/bean/widget/mouse_help.dart';

/// What the controls on the picture lie on: dark, a little see-through, and
/// with a fine edge of light.
///
/// Apple's own glass takes the picture behind it anew for each frame. Beside a
/// video that is upscaled the phone couldn't keep up with that, and the
/// controls stuttered on their way in. This costs next to nothing.
class PlayerSurface extends StatelessWidget {
  const PlayerSurface({
    super.key,
    required this.child,
    this.radius,
    this.isPane = false,
  });

  final Widget child;

  /// Corner radius; a capsule when null.
  final double? radius;

  /// Darker, for the rows of text on a pane.
  final bool isPane;

  @override
  Widget build(BuildContext context) {
    const edge = BorderSide(color: Color(0x2EFFFFFF), width: 0.5);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: isPane ? const Color(0xE61A1A1C) : const Color(0x8C161618),
        shape: radius == null
            ? const StadiumBorder(side: edge)
            : RoundedRectangleBorder(
                side: edge,
                borderRadius: BorderRadius.circular(radius!),
              ),
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

/// A round button on the picture.
class PlayerCircle extends StatelessWidget {
  const PlayerCircle({
    super.key,
    required this.label,
    required this.size,
    required this.onPressed,
    required this.child,
  });

  final String label;
  final double size;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => GlassPress(
        label: label,
        onPressed: onPressed,
        child: PlayerSurface(
          child: SizedBox.square(
            dimension: size,
            child: Center(child: child),
          ),
        ),
      );
}

/// Several [PlayerAction]s on one surface.
class PlayerCapsule extends StatelessWidget {
  const PlayerCapsule({
    super.key,
    required this.height,
    required this.children,
  });

  final double height;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => PlayerSurface(
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      );
}

/// One of the buttons that share a surface. A light spot answers the finger,
/// since the surface itself belongs to all of them.
class PlayerAction extends StatefulWidget {
  const PlayerAction({
    super.key,
    required this.label,
    required this.onPressed,
    required this.child,
    this.onLongPress,
    this.width = 46,
  });

  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final double width;
  final Widget child;

  @override
  State<PlayerAction> createState() => _PlayerActionState();
}

class _PlayerActionState extends State<PlayerAction> {
  bool _pressed = false;

  void _set(bool value) {
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      enabled: widget.onPressed != null,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onPressed,
      onLongPress: widget.onLongPress,
      child: MouseHelp(
        label: widget.label,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(widget.onPressed != null),
        onTapCancel: () => _set(false),
        onTapUp: (_) => _set(false),
        onTap: widget.onPressed,
        onLongPress: widget.onLongPress,
        child: SizedBox(
          width: widget.width,
          height: double.infinity,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: AnimatedOpacity(
                    opacity: _pressed ? 1 : 0,
                    duration: Duration(milliseconds: _pressed ? 60 : 260),
                    child: const DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Color(0x2EFFFFFF),
                        shape: StadiumBorder(),
                      ),
                    ),
                  ),
                ),
              ),
              AnimatedScale(
                scale: _pressed && !still ? 1.12 : 1,
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: widget.child,
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
