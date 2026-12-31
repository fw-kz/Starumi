import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/app_tab_bar.dart';
import 'package:kazumi/bean/widget/hover.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/bean/widget/star_logo.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/theme.dart';
import 'package:window_manager/window_manager.dart';

/// What is around the pages on a computer: the title bar of the window, and a
/// sidebar in the place of the phone's tab bar.
class DesktopFrame extends StatefulWidget {
  const DesktopFrame({super.key, required this.child});

  final Widget child;

  static const titleBar = 38.0;

  /// Room at the left of the pages for the sidebar, which floats over what
  /// scrolls past.
  static const _side = 82.0;
  static const _sideInset = 16.0;

  /// Pages that want the window to themselves, such as the player.
  static final _immersive = ValueNotifier<Set<Object>>(const {});

  static void _want(Object page, bool wanted) {
    final pages = {..._immersive.value};
    if (wanted ? pages.add(page) : pages.remove(page)) _immersive.value = pages;
  }

  @override
  State<DesktopFrame> createState() => _DesktopFrameState();
}

class _DesktopFrameState extends State<DesktopFrame> {
  final _window = AppWindow.instance;
  final _content = GlobalKey();

  bool get _isImmersive => DesktopFrame._immersive.value.isNotEmpty;

  void _back() {
    if (KazumiMenuButton.closeOpen()) return;
    unawaited(rootNavigatorKey.currentState?.maybePop());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        KazumiMenuButton.closeOpen()) {
      return KeyEventResult.handled;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.f11 when !_window.small.value:
        unawaited(_window.setFullscreen(!_window.fullscreen.value));
      case LogicalKeyboardKey.escape when _window.small.value:
        unawaited(_window.setSmall(false));
      case LogicalKeyboardKey.escape when _window.fullscreen.value:
        unawaited(_window.setFullscreen(false));
      case LogicalKeyboardKey.escape || LogicalKeyboardKey.browserBack:
        _back();
      case LogicalKeyboardKey.arrowLeft when keys.isAltPressed:
        _back();
      case LogicalKeyboardKey.keyF || LogicalKeyboardKey.keyK
          when keys.isControlPressed && !_isImmersive:
        TabBarModel.instance.onSearch?.call();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: _onKey,
    child: Listener(
      // The extra button beside the thumb.
      onPointerDown: (event) {
        if (event.buttons & kBackMouseButton != 0) _back();
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([
          DesktopFrame._immersive,
          _window.fullscreen,
          _window.small,
          TabBarModel.instance,
        ]),
        builder: (context, _) => LayoutBuilder(builder: _build),
      ),
    ),
  );

  Widget _build(BuildContext context, BoxConstraints window) {
    final media = MediaQuery.of(context);
    // Neither has room for a title bar.
    final fullscreen = _window.fullscreen.value || _window.small.value;
    final immersive = _isImmersive;
    final bar = fullscreen ? 0.0 : DesktopFrame.titleBar;
    // On the pages before the tabs there is nowhere to go yet.
    final hasSide = !immersive && TabBarModel.instance.onSelected != null;
    // A page scrolls under the title bar, as it does under the clock of a
    // phone. The player starts below it, since its picture shouldn't.
    final above = immersive ? bar : 0.0;
    final inside = EdgeInsets.only(
      top: immersive ? 0 : bar,
      left: hasSide ? DesktopFrame._side : 0,
    );
    final size = Size(window.maxWidth, window.maxHeight - above);
    return ColoredBox(
      color: immersive
          ? Colors.black
          : Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: above,
            width: size.width,
            height: size.height,
            child: MediaQuery(
              key: _content,
              data: media.copyWith(
                size: size,
                padding: inside,
                viewPadding: inside,
              ),
              child: ClipRect(child: widget.child),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: DesktopFrame._sideInset + _Sidebar.width,
            // The names of the buttons are beside it.
            child: _SideIn(
              child: !hasSide
                  ? null
                  : Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: DesktopFrame._sideInset,
                          width: _Sidebar.width,
                          top: 14,
                          child: const Center(child: _Brand()),
                        ),
                        Positioned(
                          left: DesktopFrame._sideInset,
                          top: bar,
                          bottom: 0,
                          child: const Center(
                            child: Material(
                              type: MaterialType.transparency,
                              child: _Sidebar(),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          if (!fullscreen)
            Positioned(
              left: 0,
              top: 0,
              right: 0,
              height: bar,
              child: _TitleBar(onDark: immersive),
            ),
        ],
      ),
    );
  }
}

/// Gives [child] the whole window for as long as it is there.
class Immersive extends StatefulWidget {
  const Immersive({super.key, required this.child});

  final Widget child;

  @override
  State<Immersive> createState() => _ImmersiveState();
}

class _ImmersiveState extends State<Immersive> {
  Animation<double>? _coming;
  bool _isTold = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final coming = ModalRoute.of(context)?.animation;
    if (_coming == null && coming == null) return _tell(true);
    if (coming == _coming) return;
    _coming?.removeListener(_follow);
    _coming = coming?..addListener(_follow);
    _follow();
  }

  /// The frame changes while this page hides the one below, which would be seen
  /// moving aside otherwise.
  void _follow() {
    final coming = _coming!;
    _tell(coming.value > 0.4 && coming.status != AnimationStatus.reverse);
  }

  @override
  void dispose() {
    _coming?.removeListener(_follow);
    _tell(false);
    super.dispose();
  }

  // The frame is above this page, and can't change while that is built.
  void _tell(bool wanted) {
    if (!isDesktop || wanted == _isTold) return;
    _isTold = wanted;
    scheduleMicrotask(() => DesktopFrame._want(this, wanted));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Lets the sidebar slide in from the edge, and out again. What is out isn't
/// there, since its glass would be work for nothing beside a video.
class _SideIn extends StatelessWidget {
  const _SideIn({required this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 320),
    switchInCurve: DeskMotion.glide,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [...previous, ?current],
    ),
    transitionBuilder: (child, way) => AnimatedBuilder(
      animation: way,
      child: child,
      builder: (context, child) => Transform.translate(
        offset: Offset(-90 * (1 - way.value), 0),
        child: child,
      ),
    ),
    child: child,
  );
}

/// Moves the window, and has the three buttons of Windows.
class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.onDark});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final window = AppWindow.instance;
    final dark = onDark || Theme.of(context).brightness == Brightness.dark;
    return Row(
      children: [
        const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
        // Some pages are dark at the top in a light app, too.
        DecoratedBox(
          decoration: BoxDecoration(
            color: dark ? null : const Color(0xB3F2F2F7),
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(12),
            ),
          ),
          child: Row(
            children: [
              _WindowButton(
                label: 'Minimise',
                sign: _Sign.minimise,
                dark: dark,
                onPressed: window.minimise,
              ),
              ValueListenableBuilder(
                valueListenable: window.maximised,
                builder: (_, maximised, _) => _WindowButton(
                  label: maximised ? 'Restore' : 'Maximise',
                  sign: maximised ? _Sign.restore : _Sign.maximise,
                  dark: dark,
                  onPressed: window.toggleMaximised,
                ),
              ),
              _WindowButton(
                label: 'Close',
                sign: _Sign.close,
                dark: dark,
                onPressed: window.close,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

enum _Sign { minimise, maximise, restore, close }

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    required this.label,
    required this.sign,
    required this.dark,
    required this.onPressed,
  });

  final String label;
  final _Sign sign;
  final bool dark;
  final VoidCallback onPressed;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _isOver = false;

  @override
  Widget build(BuildContext context) {
    final closes = widget.sign == _Sign.close;
    final ink = widget.dark || closes && _isOver ? Colors.white : Colors.black;
    return Semantics(
      button: true,
      label: widget.label,
      child: MouseRegion(
        onEnter: (_) => setState(() => _isOver = true),
        onExit: (_) => setState(() => _isOver = false),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: ColoredBox(
            color: !_isOver
                ? Colors.transparent
                : closes
                ? const Color(0xFFC42B1C)
                : ink.withValues(alpha: 0.12),
            child: SizedBox(
              width: 46,
              height: double.infinity,
              child: CustomPaint(painter: _SignPainter(widget.sign, ink)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SignPainter extends CustomPainter {
  const _SignPainter(this.sign, this.color);

  final _Sign sign;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: 10,
      height: 10,
    );
    switch (sign) {
      case _Sign.minimise:
        canvas.drawLine(box.centerLeft, box.centerRight, pen);
      case _Sign.maximise:
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(1.5)),
          pen,
        );
      case _Sign.restore:
        canvas
          ..drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(
                box.left,
                box.top + 2.5,
                box.right - 2.5,
                box.bottom,
              ),
              const Radius.circular(1.5),
            ),
            pen,
          )
          ..drawPath(
            Path()
              ..moveTo(box.left + 2.5, box.top)
              ..lineTo(box.right - 1.5, box.top)
              ..quadraticBezierTo(box.right, box.top, box.right, box.top + 1.5)
              ..lineTo(box.right, box.bottom - 2.5),
            pen,
          );
      case _Sign.close:
        canvas
          ..drawLine(box.topLeft, box.bottomRight, pen)
          ..drawLine(box.topRight, box.bottomLeft, pen);
    }
  }

  @override
  bool shouldRepaint(_SignPainter old) =>
      old.sign != sign || old.color != color;
}

/// The star of the app, on a dark tile in light mode, as it is white.
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? const StarLogo(size: 34)
      : Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(9),
          ),
          child: const StarLogo(size: 27),
        );
}

/// A pill of dark glass that floats over the pages, with one round light that
/// moves to where you are.
class _Sidebar extends StatefulWidget {
  const _Sidebar();

  static const width = 60.0;
  static const _inset = 6.0;
  static const _button = width - 2 * _inset;
  static const _gap = 6.0;
  static const _line = 17.0;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  static const _inset = _Sidebar._inset;
  static const _button = _Sidebar._button;
  static const _gap = _Sidebar._gap;
  static const _line = _Sidebar._line;

  /// The button under the mouse.
  int? _over;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TabBarModel.instance,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final model = TabBarModel.instance;
    void tab(int index) => model.onSelected?.call(index);
    void page(String path) => model.onPage?.call(path);
    final here = model.page;
    final entries =
        <({String label, IconData icon, bool here, VoidCallback go})>[
          (
            label: 'Discover',
            icon: SF.homeFill,
            here: here == null && model.index == 0,
            go: () => tab(0),
          ),
          (
            label: 'Search',
            icon: SF.search,
            here: here == TabBarModel.searchPage,
            go: () => model.onSearch?.call(),
          ),
          (
            label: 'Library',
            icon: SF.bookmarkFill,
            here: here == null && model.index == 1,
            go: () => tab(1),
          ),
          (
            label: 'My videos',
            icon: SF.download,
            here: here == TabBarModel.videosPage,
            go: () => page(TabBarModel.videosPage),
          ),
          (
            label: 'Modules',
            icon: SF.modulesFill,
            here: here == TabBarModel.modulesPage,
            go: () => page(TabBarModel.modulesPage),
          ),
          (
            label: 'Settings',
            icon: SF.tabSettings,
            here: here == null && model.index == 2,
            go: () => tab(2),
          ),
        ];
    // The line is above these.
    const second = 4;
    double topOf(int index) =>
        _inset +
        index * (_button + _gap) +
        (index >= second ? _line - _gap : 0);
    final chosen = entries.indexWhere((entry) => entry.here);
    final height = topOf(entries.length - 1) + _button + _inset;
    final still = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      // A dialog is open.
      ignoring: model.hasPopup,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          _SideGlass(
            child: SizedBox(
              width: _Sidebar.width,
              height: height,
              child: Stack(
                children: [
                  if (chosen >= 0)
                    AnimatedPositioned(
                      duration: Duration(milliseconds: still ? 0 : 380),
                      curve: Curves.easeOutBack,
                      left: _inset,
                      top: topOf(chosen),
                      width: _button,
                      height: _button,
                      child: const _Light(),
                    ),
                  Positioned(
                    left: 14,
                    right: 14,
                    top: topOf(second) - _line / 2 - 0.5,
                    height: 1,
                    child: const ColoredBox(color: Color(0x1FFFFFFF)),
                  ),
                  for (final (index, entry) in entries.indexed)
                    Positioned(
                      left: _inset,
                      top: topOf(index),
                      width: _button,
                      height: _button,
                      child: _SideButton(
                        label: entry.label,
                        icon: entry.icon,
                        isSelected: entry.here,
                        isOver: _over == index,
                        onOver: (isOver) => setState(
                          () => _over = isOver
                              ? index
                              : _over == index
                              ? null
                              : _over,
                        ),
                        onPressed: entry.go,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_over case final over?)
            Positioned(
              left: _Sidebar.width + 10,
              top: topOf(over),
              height: _button,
              child: Center(
                child: TweenAnimationBuilder(
                  tween: Tween(begin: still ? 1.0 : 0.0, end: 1.0),
                  duration: const Duration(milliseconds: 200),
                  curve: DeskMotion.glide,
                  builder: (_, way, child) => Transform.translate(
                    offset: Offset(-10 * (1 - way), 0),
                    child: Opacity(opacity: way.clamp(0, 1), child: child),
                  ),
                  child: _Name(entries[over].label),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Dark glass in light mode as well, like the buttons on a picture.
class _SideGlass extends StatelessWidget {
  const _SideGlass({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const ShapeDecoration(
      shape: StadiumBorder(),
      shadows: [
        BoxShadow(
          color: Color(0x73000000),
          blurRadius: 30,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: ClipPath(
      clipper: const ShapeBorderClipper(shape: StadiumBorder()),
      child: BackdropFilter(
        filter: ui.ImageFilter.compose(
          outer: const ColorFilter.matrix(_vivid),
          inner: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        ),
        child: CustomPaint(
          foregroundPainter: const _Rim(),
          child: DecoratedBox(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x8C1E1E21), Color(0x9E121214)],
              ),
            ),
            child: child,
          ),
        ),
      ),
    ),
  );

  /// What is behind glass looks richer through it.
  static const _vivid = <double>[
    1.55, -0.43, -0.12, 0, 0, //
    -0.18, 1.30, -0.12, 0, 0, //
    -0.18, -0.43, 1.61, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

/// The light that catches the edge of the glass, at the top and the bottom.
class _Rim extends CustomPainter {
  const _Rim();

  @override
  void paint(Canvas canvas, Size size) {
    final edge = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        edge.deflate(0.5),
        Radius.circular(size.width / 2),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x4DFFFFFF), Color(0x17FFFFFF), Color(0x33FFFFFF)],
        ).createShader(edge),
    );
  }

  @override
  bool shouldRepaint(_Rim old) => false;
}

/// Behind the button of the page that is open.
class _Light extends StatelessWidget {
  const _Light();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.fromBorderSide(
        BorderSide(color: Color(0x3DFFFFFF), width: 0.8),
      ),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x40FFFFFF), Color(0x1FFFFFFF)],
      ),
    ),
  );
}

/// What a button leads to, beside it while the mouse is there.
class _Name extends StatelessWidget {
  const _Name(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: const ShapeDecoration(
          color: Color(0xF02A2A2C),
          shape: StadiumBorder(
            side: BorderSide(color: Color(0x26FFFFFF), width: 0.7),
          ),
          shadows: [BoxShadow(color: Color(0x66000000), blurRadius: 14)],
        ),
        child: Text(
          name,
          softWrap: false,
          style: const TextStyle(
            fontFamily: AppleFont.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ),
    ),
  );
}

class _SideButton extends StatelessWidget {
  const _SideButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.isOver,
    required this.onOver,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool isSelected;
  final bool isOver;
  final ValueChanged<bool> onOver;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isSelected,
    label: label,
    excludeSemantics: true,
    onTap: onPressed,
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onOver(true),
      onExit: (_) => onOver(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Center(
          child: AnimatedScale(
            scale: isOver && !MediaQuery.disableAnimationsOf(context)
                ? 1.16
                : 1,
            duration: const Duration(milliseconds: 260),
            curve: DeskMotion.glide,
            child: TweenAnimationBuilder(
              tween: ColorTween(
                end: isSelected
                    ? chosenAccent() ?? Colors.white
                    : Colors.white.withValues(alpha: isOver ? 0.95 : 0.62),
              ),
              duration: const Duration(milliseconds: 220),
              builder: (_, color, _) => SFIcon(icon, size: 22, color: color),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Adds arrows to what scrolls sideways, which a mouse can't pull.
class DesktopScrollBehavior extends MaterialScrollBehavior {
  const DesktopScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final controller = details.controller;
    if (axisDirectionToAxis(details.direction) == Axis.horizontal) {
      return controller == null
          ? child
          : _SideArrows(controller: controller, child: child);
    }
    return super.buildScrollbar(context, child, details);
  }
}

class _SideArrows extends StatefulWidget {
  const _SideArrows({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  State<_SideArrows> createState() => _SideArrowsState();
}

class _SideArrowsState extends State<_SideArrows> {
  bool _isOver = false;

  void _go(int way) {
    final position = widget.controller.position;
    final step = position.viewportDimension * 0.8;
    final to = (position.pixels + way * step).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (widget.controller case final PageController pages) {
      unawaited(
        pages.animateToPage(
          (pages.page! + way).round(),
          duration: const Duration(milliseconds: 700),
          curve: DeskMotion.settle,
        ),
      );
    } else {
      unawaited(
        position.animateTo(
          to,
          duration: const Duration(milliseconds: 650),
          curve: DeskMotion.settle,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _isOver = true),
    onExit: (_) => setState(() => _isOver = false),
    child: Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_isOver,
            child: AnimatedOpacity(
            opacity: _isOver ? 1 : 0,
            duration: const Duration(milliseconds: 200),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                if (!widget.controller.hasClients ||
                    widget.controller.positions.length != 1) {
                  return const SizedBox.shrink();
                }
                final position = widget.controller.position;
                if (!position.hasContentDimensions ||
                    !position.hasViewportDimension ||
                    // Too low for them, such as a row of pills.
                    !position.hasPixels) {
                  return const SizedBox.shrink();
                }
                return LayoutBuilder(
                  builder: (context, box) {
                    final size = box.maxHeight < 60 ? 26.0 : 40.0;
                    if (box.maxHeight < 30) return const SizedBox.shrink();
                    return Stack(
                      children: [
                        if (position.pixels > position.minScrollExtent + 1)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _Arrow(
                              icon: SF.back,
                              label: 'Back',
                              size: size,
                              onPressed: () => _go(-1),
                            ),
                          ),
                        if (position.pixels < position.maxScrollExtent - 1)
                          Align(
                            alignment: Alignment.centerRight,
                            child: _Arrow(
                              icon: SF.chevronRight,
                              label: 'More',
                              size: size,
                              onPressed: () => _go(1),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Arrow extends StatelessWidget {
  const _Arrow({
    required this.icon,
    required this.label,
    required this.size,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Semantics(
      button: true,
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onPressed,
          child: HoverGrow(
            scale: 1.1,
            child: Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xD91C1C1E),
              boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 12)],
            ),
            child: SFIcon(icon, size: size * 0.45, color: Colors.white),
          ),
          ),
        ),
      ),
    ),
  );
}
