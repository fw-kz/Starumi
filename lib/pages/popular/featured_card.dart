import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/glass.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/bean/widget/title_block.dart';
import 'package:kazumi/bean/widget/title_logo.dart';
import 'package:kazumi/bean/widget/wide_show.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/menu/route_visibility.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/show_palette.dart';

/// The big card at the top of Discover, one show at a time.
class FeaturedCard extends StatefulWidget {
  const FeaturedCard({
    super.key,
    required this.items,
    required this.label,
    required this.onColour,
    required this.onPlay,
  });

  final List<BangumiItem> items;
  final String label;

  /// Told the shade the page behind should take.
  final ValueChanged<Color> onColour;
  final ValueChanged<BangumiItem> onPlay;

  @override
  State<FeaturedCard> createState() => _FeaturedCardState();
}

class _FeaturedCardState extends State<FeaturedCard> {
  final _pages = PageController();
  late List<BangumiItem> _items = widget.items;
  Timer? _timer;
  int _index = 0;
  bool _menuOpen = false;

  /// The mouse is on the card, which holds still then.
  bool _isOver = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tellColour();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _restart();
  }

  @override
  void didUpdateWidget(FeaturedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    List<int> ids(List<BangumiItem> items) => [for (final item in items) item.id];
    if (listEquals(ids(oldWidget.items), ids(widget.items))) return;
    // A newer list came in. The show on the card stays, and the others change
    // around it.
    final shown = _items[_index].id;
    _items = [...widget.items];
    _index = math.min(_index, _items.length - 1);
    final place = _items.indexWhere((item) => item.id == shown);
    if (place >= 0) {
      _items.insert(_index, _items.removeAt(place));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tellColour();
      });
    }
  }

  void _tellColour() {
    final palette =
        ShowPalette.parse(_items[_index].images['color']) ??
            ShowPalette.neutral;
    widget.onColour(palette.glow);
  }

  void _pause() => _timer?.cancel();

  void _restart() {
    _pause();
    if (!mounted) return;
    if (_menuOpen ||
        _isOver ||
        MediaQuery.disableAnimationsOf(context) ||
        RouteVisibility.isHiddenOf(context)) {
      return;
    }
    _timer = Timer.periodic(const Duration(seconds: 7), (_) {
      if (!_pages.hasClients) return;
      _pages.animateToPage(
        (_index + 1) % _items.length,
        duration: Duration(milliseconds: isDesktop ? 900 : 500),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _pause();
    _pages.dispose();
    super.dispose();
  }

  /// Lets the show's page grow out of the card.
  void _open(VoidCallback push) => ZoomCard.open(context, push);

  @override
  Widget build(BuildContext context) => ZoomCard(
        radius: 26,
        border: const Color(0x38FFFFFF),
        shadow: const BoxShadow(
            color: Color(0x59000000), blurRadius: 30, offset: Offset(0, 14)),
        face: (_) =>
            _card(_FeaturedShow(item: _items[_index], still: true)),
        // Holds still under a finger and while the library menu is open.
        child: _card(
          MouseRegion(
            opaque: false,
            onEnter: (_) {
              _isOver = true;
              _pause();
            },
            onExit: (_) {
              _isOver = false;
              _restart();
            },
            child: Listener(
            onPointerDown: (_) => _pause(),
            onPointerUp: (_) => _restart(),
            onPointerCancel: (_) => _restart(),
            // While the shows slide they don't take clicks, so the card does.
            child: GestureDetector(
              onTap: !isDesktop
                  ? null
                  : () {
                      final item = _items[_index];
                      _open(() =>
                          context.pushNamed('/info/', arguments: item));
                    },
              child: PageView.builder(
              controller: _pages,
              itemCount: _items.length,
              onPageChanged: (index) {
                setState(() => _index = index);
                _tellColour();
                _restart();
              },
              itemBuilder: (context, index) {
                final item = _items[index];
                final show = _FeaturedShow(
                  item: item,
                  still: RouteVisibility.isCoveredOf(context),
                  onOpen: () => _open(() =>
                      this.context.pushNamed('/info/', arguments: item)),
                  onPlay: () => _open(() => widget.onPlay(item)),
                  onMenu: (open) {
                    _menuOpen = open;
                    _restart();
                  },
                );
                if (!isDesktop) return show;
                // One picture slides over the other, which moves more slowly.
                return ClipRect(
                  child: AnimatedBuilder(
                    animation: _pages,
                    child: show,
                    builder: (context, child) {
                      final at = _pages.hasClients &&
                              _pages.position.hasContentDimensions
                          ? _pages.page!
                          : index.toDouble();
                      final off = (at - index).clamp(-1.0, 1.0);
                      return FractionalTranslation(
                        translation: Offset(off * 0.4, 0),
                        child: child,
                      );
                    },
                  ),
                );
              },
            ),
            ),
          ),
          ),
        ),
      );

  Widget _card(Widget show) => Stack(
        fit: StackFit.expand,
        children: [
          show,
          Align(
            alignment: Alignment.topCenter,
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _Chip(
                      child: Text(
                        widget.label,
                        style: Theme.of(context)
                            .textTheme
                            .labelMedium
                            ?.copyWith(color: Colors.white),
                      ),
                    ),
                    ExcludeSemantics(child: _Chip(child: _dots())),
                  ],
                ),
              ),
            ),
          ),
        ],
      );

  Widget _dots() => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _items.length; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: EdgeInsets.only(left: i == 0 ? 0 : 6),
              width: i == _index ? 16 : 6,
              height: 6,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                color: i == _index ? Colors.white : const Color(0x80FFFFFF),
              ),
            ),
        ],
      );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: const ShapeDecoration(
          color: Color(0x8C1C1C1E),
          shape: StadiumBorder(),
        ),
        child: child,
      );
}

class _FeaturedShow extends StatelessWidget {
  const _FeaturedShow({
    required this.item,
    required this.still,
    this.onOpen,
    this.onPlay,
    this.onMenu,
  });

  final BangumiItem item;

  /// Whether the card is out of sight or on the move, when the system's own
  /// library button can't be on it.
  final bool still;
  final VoidCallback? onOpen;
  final VoidCallback? onPlay;

  /// The library menu opened or closed.
  final ValueChanged<bool>? onMenu;

  @override
  Widget build(BuildContext context) {
    if (isDesktop) {
      return MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onOpen,
          child: WideShow(
            item: item,
            line: item.metaTags.take(3).join('  •  '),
            top: 50,
            buttons: [
              PlayPill(onPressed: onPlay ?? () {}),
              CollectButton.glass(
                bangumiItem: item,
                size: TitleBlock.buttonHeight,
                still: still,
                onOpen: () => onMenu?.call(true),
                onClose: () => onMenu?.call(false),
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      onTap: onOpen,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          fit: StackFit.expand,
          children: [
            NetworkImgLayer(
              src: item.images['large'],
              width: box.maxWidth,
              height: box.maxHeight,
              borderRadius: BorderRadius.zero,
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x33000000),
                    Color(0x00000000),
                    Color(0x00000000),
                    Color(0x99000000),
                    Color(0xE6000000),
                  ],
                  stops: [0, 0.2, 0.42, 0.72, 1],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: TitleBlock(
                title: TitleLogo(item: item),
                line: item.metaTags.take(3).join('  •  '),
                buttons: Row(
                  children: [
                    Expanded(child: PlayPill(onPressed: onPlay ?? () {})),
                    const SizedBox(
                        width: TitleBlock.sideButton - TitleBlock.buttonHeight),
                    CollectButton.glass(
                      bangumiItem: item,
                      size: TitleBlock.buttonHeight,
                      still: still,
                      onOpen: () => onMenu?.call(true),
                      onClose: () => onMenu?.call(false),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
