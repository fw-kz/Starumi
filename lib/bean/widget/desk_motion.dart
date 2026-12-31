part of 'page_motion.dart';

/// How pages move on a computer. A page as wide as a window can't grow out of
/// an upright poster in one piece: either would have to be squeezed. So the
/// poster flies to its place on the page, and the page comes up behind it.
abstract final class DeskMotion {
  static const opening = Duration(milliseconds: 520);
  static const closing = Duration(milliseconds: 380);

  /// Sets off quickly and glides to a stop.
  static const glide = Cubic(0.16, 1, 0.3, 1);

  /// Softer at the start, for what is already on the screen.
  static const settle = Cubic(0.32, 0.72, 0, 1);

  static double part(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);
}

/// The clock of a page that moves on a computer. Everything on the page has a
/// curve of its own, so this one runs evenly.
class _Clock extends Simulation {
  _Clock(this._start, this._end, Duration whole)
      : _speed = 1e6 / whole.inMicroseconds;

  final double _start;
  final double _end;
  final double _speed;
  double? _late;

  /// The first frame of a new page takes long, and must not count.
  double _since(double time) {
    if (time <= 0) return 0;
    return time - (_late ??= math.max(0.0, time - 1 / 120));
  }

  double _at(double time) {
    final way = _since(time) * _speed;
    return _start < _end
        ? math.min(_end, _start + way)
        : math.max(_end, _start - way);
  }

  @override
  double x(double time) => _at(time);

  @override
  double dx(double time) =>
      isDone(time) ? 0 : (_start < _end ? _speed : -_speed);

  @override
  bool isDone(double time) => _at(time) == _end;
}

/// Where a page is on its way, for all its parts.
class _DeskPose {
  const _DeskPose({
    required this.flight,
    required this.shown,
    required this.near,
  });

  /// From the card, 0, to the place on the page, 1.
  final double flight;

  /// How solid the page is.
  final double shown;

  /// How close the page is to its own place.
  final double near;

  static const arrived = _DeskPose(flight: 1, shown: 1, near: 1);
}

class _DeskMoving extends StatelessWidget {
  const _DeskMoving({required this.route, required this.child});

  final _MotionRoute route;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pose = route._pose;
    final size = route._size;
    final origin = route._origin;
    final moving = !identical(pose, _DeskPose.arrived);
    final below =
        route._isStill ? 0.0 : route.secondaryAnimation?.value ?? 0;

    // The page under another one steps back.
    final back = 1 - 0.03 * Curves.easeInOutCubic.transform(below);
    final target = route._target?._place;
    final card = moving && origin != null && route._screen != null
        ? origin.placeOn(route._screen!)
        : null;
    final flies = card != null && target != null;
    final opens = card != null && target == null;

    final slide = switch (route._motion) {
      _ when card != null || route._isStill => Offset.zero,
      PageMotion.push => Offset(44 * (1 - pose.near), 0),
      PageMotion.fade => Offset(0, 14 * (1 - pose.near)),
    };
    final scale = back * (card == null ? 1 : 0.975 + 0.025 * pose.near);
    final transform = !moving && below == 0
        ? Matrix4.identity()
        : (Matrix4.translationValues(slide.dx, slide.dy, 0)
          ..translateByDouble(size.width / 2, size.height / 2, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1)
          ..translateByDouble(-size.width / 2, -size.height / 2, 0, 1));
    // Without a place for the picture on the page, the page opens out of the
    // card like a window.
    final window = opens
        ? Rect.lerp(card, Offset.zero & size, pose.flight)!
        : null;

    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: ColoredBox(
            color: Colors.black.withValues(
                alpha: moving && card != null ? 0.45 * pose.shown : 0),
          ),
        ),
        ClipRRect(
          clipBehavior: window == null ? Clip.none : Clip.antiAlias,
          clipper: window == null
              ? null
              : _Window(RRect.fromRectAndRadius(
                  window,
                  Radius.circular(
                      lerpDouble(origin!.card.radius, 0, pose.flight)!
                          .clamp(0.0, 200.0)),
                )),
          child: Transform(
            transform: transform,
            child: Opacity(
              opacity: pose.shown,
              child: IgnorePointer(
                ignoring: route._leaving,
                child: _Carrier(route: route, child: child),
              ),
            ),
          ),
        ),
        if (flies || opens)
          _FlyingCard(
            origin: origin!,
            place: flies
                ? Rect.lerp(card, target, pose.flight)!
                    .translate(0, -26 * math.sin(math.pi * pose.flight.clamp(0.0, 1.0)))
                : window!,
            radius: lerpDouble(origin.card.radius,
                    flies ? route._target!.widget.radius : 0, pose.flight)!
                .clamp(0.0, 200.0),
            lift: flies ? pose.flight.clamp(0.0, 1.0) : 0,
            opacity: flies
                ? 1
                : 1 - Curves.easeInOut.transform(
                    DeskMotion.part(pose.flight, 0.05, 0.55)),
          ),
      ],
    );
  }
}

class _Window extends CustomClipper<RRect> {
  const _Window(this.shape);

  final RRect shape;

  @override
  RRect getClip(Size size) => shape;

  @override
  bool shouldReclip(_Window old) => shape != old.shape;
}

/// The card's picture between its two places.
class _FlyingCard extends StatelessWidget {
  const _FlyingCard({
    required this.origin,
    required this.place,
    required this.radius,
    required this.lift,
    required this.opacity,
  });

  final _Origin origin;
  final Rect place;
  final double radius;

  /// How far above the page it seems to be.
  final double lift;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0) return const SizedBox.shrink();
    final corners = BorderRadius.circular(radius);
    return Stack(
      children: [
        Positioned.fromRect(
          rect: place,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: Opacity(
                opacity: opacity,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: corners,
                    boxShadow: lift == 0
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.5 * lift),
                              blurRadius: 34 * lift,
                              offset: Offset(0, 14 * lift),
                            ),
                          ],
                  ),
                  child: ClipRRect(
                    borderRadius: corners,
                    child: FittedBox(
                      fit: BoxFit.cover,
                      clipBehavior: Clip.hardEdge,
                      child: SizedBox.fromSize(
                        size: origin.size,
                        child: origin.face,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The place on a page that the picture of a [ZoomCard] flies to. It stays
/// empty until the picture is there.
class ZoomTarget extends StatefulWidget {
  const ZoomTarget({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  State<ZoomTarget> createState() => _ZoomTargetState();
}

class _ZoomTargetState extends State<ZoomTarget> {
  _MotionRoute? _route;

  /// Where it is on the screen right now.
  Rect? get _place {
    final box = mounted ? context.findRenderObject() : null;
    final screen = _route?._screen;
    if (box is! RenderBox || !box.attached || !box.hasSize || screen == null) {
      return null;
    }
    return MatrixUtils.transformRect(
        box.getTransformTo(screen), Offset.zero & box.size);
  }

  /// Whether it can be seen, and the page isn't scrolled away from it.
  bool get _isInSight {
    final place = _place;
    final size = _route?._size;
    if (place == null || size == null) return false;
    final seen = place.intersect(Offset.zero & size);
    return seen.width > 0 && seen.height > place.height * 0.6;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = _Carrier.of(context);
    if (route == _route) return;
    if (_route?._target == this) _route!._target = null;
    _route = route;
    if (route != null && route._isDesk && route._origin != null) {
      route._target = this;
    }
  }

  @override
  void dispose() {
    if (_route?._target == this) _route!._target = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final route = _route;
    final origin = route?._origin;
    if (route == null || !route._isDesk || origin == null) return widget.child;
    return AnimatedBuilder(
      animation: route.animation!,
      builder: (context, child) => Opacity(
        opacity:
            route.animation!.isCompleted || route._origin == null ? 1 : 0,
        child: child,
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          // The same picture, there at once, until the larger one is loaded.
          Positioned.fill(
            child: ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: FittedBox(
                  fit: BoxFit.cover,
                  clipBehavior: Clip.hardEdge,
                  child: SizedBox.fromSize(
                      size: origin.size, child: origin.face),
                ),
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

/// A part of a page that rises into its place while the page opens, one after
/// the other in the order of [step]. On a phone it is just there.
class Arrive extends StatelessWidget {
  const Arrive({super.key, required this.step, this.from, required this.child});

  final int step;

  /// Where it comes from; from below unless told otherwise.
  final Offset? from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = _Carrier.of(context);
    if (route == null || !route._isDesk || route._isStill) return child;
    final start = 0.12 + step * 0.075;
    return AnimatedBuilder(
      animation: route.animation!,
      child: child,
      builder: (context, child) {
        final t = route._arrived;
        final u = DeskMotion.part(t, start, math.min(1, start + 0.6));
        final way = 1 - DeskMotion.glide.transform(u);
        return Transform.translate(
          offset: (from ?? const Offset(0, 28)) * way,
          child: Opacity(
            opacity: Curves.easeOut.transform((u * 1.8).clamp(0.0, 1.0)),
            child: child,
          ),
        );
      },
    );
  }
}

/// A wide picture that draws back a little as its page opens.
class ArriveBack extends StatelessWidget {
  const ArriveBack({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = _Carrier.of(context);
    if (route == null || !route._isDesk || route._isStill) return child;
    return ClipRect(
      child: AnimatedBuilder(
        animation: route.animation!,
        child: child,
        builder: (context, child) => Transform.scale(
          scale: 1 +
              0.09 *
                  (1 -
                      DeskMotion.glide.transform(route._arrived)),
          child: child,
        ),
      ),
    );
  }
}
