import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/utils/platform.dart';

/// Tells [builder] whether the mouse is over it. Never on a phone.
class Hover extends StatefulWidget {
  const Hover({super.key, this.cursor = MouseCursor.defer, required this.builder});

  final MouseCursor cursor;
  final Widget Function(BuildContext context, bool isOver) builder;

  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _isOver = false;

  void _set(bool isOver) {
    if (mounted && isOver != _isOver) setState(() => _isOver = isOver);
  }

  @override
  Widget build(BuildContext context) => !isDesktop
      ? widget.builder(context, false)
      : MouseRegion(
          cursor: widget.cursor,
          onEnter: (_) => _set(true),
          onExit: (_) => _set(false),
          child: widget.builder(context, _isOver),
        );
}

/// Grows a little towards the mouse.
class HoverGrow extends StatelessWidget {
  const HoverGrow({super.key, this.scale = 1.05, required this.child});

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => !isDesktop
      ? child
      : Hover(
          builder: (context, isOver) => AnimatedScale(
            scale: isOver && !MediaQuery.disableAnimationsOf(context)
                ? scale
                : 1,
            duration: const Duration(milliseconds: 260),
            curve: DeskMotion.glide,
            child: child,
          ),
        );
}

/// Fades in and rises when it is first there, each a moment after the one
/// before it. Only on a computer.
class Appear extends StatefulWidget {
  const Appear({
    super.key,
    this.order = 0,
    this.isNew = true,
    this.rise = 18,
    required this.child,
  });

  final int order;

  /// Whether it has just come. What was only out of sight is there at once.
  final bool isNew;
  final double rise;
  final Widget child;

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  static const _length = 420;
  AnimationController? _clock;
  Animation<double>? _way;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_clock != null || !isDesktop || !widget.isNew) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    final wait = 45 * widget.order.clamp(0, 9);
    final clock = _clock = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: wait + _length),
    )..forward();
    _way = CurvedAnimation(
      parent: clock,
      curve: Interval(wait / (wait + _length), 1, curve: DeskMotion.glide),
    );
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final way = _way;
    if (way == null) return widget.child;
    return AnimatedBuilder(
      animation: way,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, widget.rise * (1 - way.value)),
        child: Opacity(opacity: way.value.clamp(0.0, 1.0), child: child),
      ),
    );
  }
}

/// Plays a short fade each time [isShown] turns true, as when another tab is
/// chosen. Only on a computer.
class ShownFade extends StatefulWidget {
  const ShownFade({super.key, required this.isShown, required this.child});

  final bool isShown;
  final Widget child;

  @override
  State<ShownFade> createState() => _ShownFadeState();
}

class _ShownFadeState extends State<ShownFade>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
    value: 1,
  );

  @override
  void didUpdateWidget(ShownFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (isDesktop &&
        widget.isShown &&
        !oldWidget.isShown &&
        !MediaQuery.disableAnimationsOf(context)) {
      _clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _clock,
        child: widget.child,
        builder: (context, child) {
          final way = DeskMotion.glide.transform(_clock.value);
          return Transform.translate(
            offset: Offset(0, 16 * (1 - way)),
            child: Opacity(opacity: way.clamp(0.0, 1.0), child: child),
          );
        },
      );
}
