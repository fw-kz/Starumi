import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/app_tab_bar.dart';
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
  static const _wide = 212.0;
  static const _narrow = 76.0;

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

  void _back() => unawaited(rootNavigatorKey.currentState?.maybePop());

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.f11:
        unawaited(_window.setFullscreen(!_window.fullscreen.value));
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
          TabBarModel.instance,
        ]),
        builder: (context, _) => LayoutBuilder(builder: _build),
      ),
    ),
  );

  Widget _build(BuildContext context, BoxConstraints window) {
    final media = MediaQuery.of(context);
    final fullscreen = _window.fullscreen.value;
    final immersive = _isImmersive;
    final bar = fullscreen ? 0.0 : DesktopFrame.titleBar;
    // On the pages before the tabs there is nowhere to go yet.
    final side = immersive || TabBarModel.instance.onSelected == null
        ? 0.0
        : window.maxWidth < 1080
        ? DesktopFrame._narrow
        : DesktopFrame._wide;
    // A page scrolls under the title bar, as it does under the clock of a
    // phone. The player starts below it, since its picture shouldn't.
    final above = immersive ? bar : 0.0;
    final inside = EdgeInsets.only(top: immersive ? 0 : bar);
    final size = Size(window.maxWidth - side, window.maxHeight - above);
    return ColoredBox(
      color: immersive
          ? Colors.black
          : Theme.of(context).scaffoldBackgroundColor,
      child: Stack(
        children: [
          Positioned(
            left: side,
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
          if (side > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: side,
              child: Material(
                type: MaterialType.transparency,
                child: _Sidebar(isWide: side == DesktopFrame._wide, top: bar),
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
  @override
  void initState() {
    super.initState();
    _tell(true);
  }

  @override
  void dispose() {
    _tell(false);
    super.dispose();
  }

  // The frame is above this page, and can't change while that is built.
  void _tell(bool wanted) {
    if (!isDesktop) return;
    scheduleMicrotask(() => DesktopFrame._want(this, wanted));
  }

  @override
  Widget build(BuildContext context) => widget.child;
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

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.isWide, required this.top});

  final bool isWide;
  final double top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final model = TabBarModel.instance;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            width: 0.7,
          ),
        ),
      ),
      child: IgnorePointer(
        // A dialog is open.
        ignoring: model.hasPopup,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, top + 4, 12, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.only(left: isWide ? 6 : 0, bottom: 18),
                child: Row(
                  mainAxisAlignment: isWide
                      ? MainAxisAlignment.start
                      : MainAxisAlignment.center,
                  children: [
                    // The star is white.
                    if (theme.brightness == Brightness.dark)
                      const StarLogo(size: 34)
                    else
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFF1C1C1E),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const StarLogo(size: 27),
                      ),
                    if (isWide) ...[
                      const SizedBox(width: 8),
                      Text('Starumi', style: theme.textTheme.titleLarge),
                    ],
                  ],
                ),
              ),
              _SideButton(
                label: 'Search',
                icon: SF.search,
                isWide: isWide,
                isSelected: model.isSearching,
                onPressed: () => model.onSearch?.call(),
              ),
              const SizedBox(height: 10),
              for (final (index, tab) in appTabs.indexed)
                _SideButton(
                  label: tab.label,
                  icon: tab.icon,
                  isWide: isWide,
                  isSelected: index == model.index && !model.isSearching,
                  onPressed: () => model.onSelected?.call(index),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideButton extends StatefulWidget {
  const _SideButton({
    required this.label,
    required this.icon,
    required this.isWide,
    required this.isSelected,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool isWide;
  final bool isSelected;
  final VoidCallback onPressed;

  @override
  State<_SideButton> createState() => _SideButtonState();
}

class _SideButtonState extends State<_SideButton> {
  bool _isOver = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = widget.isSelected
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: 0.82);
    final icon = SFIcon(widget.icon, size: 21, color: color);
    final button = Semantics(
      button: true,
      selected: widget.isSelected,
      label: widget.label,
      excludeSemantics: true,
      onTap: widget.onPressed,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _isOver = true),
        onExit: (_) => setState(() => _isOver = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            height: 42,
            margin: const EdgeInsets.only(bottom: 4),
            padding: EdgeInsets.symmetric(horizontal: widget.isWide ? 12 : 0),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(
                alpha: widget.isSelected
                    ? 0.12
                    : _isOver
                    ? 0.06
                    : 0,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: widget.isWide
                ? Row(
                    children: [
                      SizedBox(width: 26, child: Center(child: icon)),
                      const SizedBox(width: 11),
                      Text(
                        widget.label,
                        style: TextStyle(
                          fontFamily: AppleFont.text,
                          fontSize: 15,
                          color: color,
                          fontWeight: widget.isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  )
                : Center(child: icon),
          ),
        ),
      ),
    );
    return widget.isWide
        ? button
        : Tooltip(message: widget.label, child: button);
  }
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
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeInOutCubic,
        ),
      );
    } else {
      unawaited(
        position.animateTo(
          to,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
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
      children: [
        widget.child,
        if (_isOver)
          Positioned.fill(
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
  );
}
