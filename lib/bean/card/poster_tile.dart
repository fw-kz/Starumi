import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/card/poster_actions.dart';
import 'package:kazumi/bean/widget/hover.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/theme.dart';

/// A 2:3 poster with the show's name under it.
class PosterTile extends StatefulWidget {
  const PosterTile({
    super.key,
    required this.item,
    required this.width,
    this.showTitle = true,
    this.onTap,
    this.badge,
    this.titleInset = 0,
  });

  final BangumiItem item;
  final double width;
  final bool showTitle;
  final VoidCallback? onTap;

  /// Small text over the poster's corner.
  final String? badge;

  /// Room left free at the end of the title.
  final double titleInset;

  static final _gap = isDesktop ? 10.0 : 7.0;

  /// One line in the middle on a computer. On a phone, where posters are
  /// narrower, two are always reserved so posters in a row stay level.
  static double heightFor(BuildContext context, double width,
          {bool showTitle = true}) =>
      width * 1.5 +
      (showTitle
          ? _gap +
              (isDesktop
                  ? MediaQuery.textScalerOf(context).scale(14) * 1.3
                  : MediaQuery.textScalerOf(context).scale(13) * 1.25 * 2) +
              2
          : 0);

  @override
  State<PosterTile> createState() => _PosterTileState();
}

class _PosterTileState extends State<PosterTile> {
  static const _gap = 7.0;
  bool _isOver = false;
  bool _isMenuOpen = false;

  BangumiItem get item => widget.item;
  double get width => widget.width;
  bool get _isLifted => _isOver || _isMenuOpen;

  void _open(BuildContext context) {
    // It flies off as the plain poster.
    setState(() => _isOver = false);
    ZoomCard.open(
      context,
      widget.onTap ?? () => context.pushNamed('/info/', arguments: item),
    );
  }

  void _hover(bool isOver) {
    if (mounted && isOver != _isOver) setState(() => _isOver = isOver);
  }

  @override
  Widget build(BuildContext context) =>
      isDesktop ? _onDesktop(context) : _onPhone(context);

  /// Lifts under the mouse, with its buttons on it.
  Widget _onDesktop(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final title = item.title;
    final height = width * 1.5;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => _hover(true),
      // One that stopped here while the page scrolled is over it, too.
      onHover: (_) => _hover(true),
      onExit: (_) => _hover(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              AnimatedSlide(
                offset: Offset(0, _isLifted && !still ? -0.012 : 0),
                duration: const Duration(milliseconds: 320),
                curve: DeskMotion.glide,
                child: AnimatedScale(
                  scale: _isLifted && !still ? 1.045 : 1,
                  duration: const Duration(milliseconds: 320),
                  curve: DeskMotion.glide,
                  child: SizedBox(
                    width: width,
                    height: height,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        AnimatedOpacity(
                          opacity: _isLifted ? 1 : 0,
                          duration: const Duration(milliseconds: 240),
                          child: const DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.all(
                                  Radius.circular(AppDesign.posterRadius)),
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x8C000000),
                                  blurRadius: 26,
                                  offset: Offset(0, 12),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Semantics(
                          button: true,
                          label: title,
                          excludeSemantics: true,
                          onTap: () => _open(context),
                          child: _picture(context),
                        ),
                        PosterActions(
                          item: item,
                          isShown: _isLifted,
                          onPlay: () => unawaited(playEpisode(context, item)),
                          onMenu: (open) {
                            if (mounted) setState(() => _isMenuOpen = open);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.showTitle) ...[
                SizedBox(height: PosterTile._gap),
                Tooltip(
                  message: title,
                  excludeFromSemantics: true,
                  waitDuration: const Duration(milliseconds: 700),
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppleFont.text,
                      fontSize: 14,
                      height: 1.3,
                      letterSpacing: -0.1,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _picture(BuildContext context) => ZoomCard(
        radius: AppDesign.posterRadius,
        border: const Color(0x2EFFFFFF),
        child: Stack(
          fit: StackFit.expand,
          children: [
            NetworkImgLayer(
              src: item.images['large'] ?? '',
              width: width,
              height: width * 1.5,
              borderRadius: BorderRadius.zero,
            ),
            if (widget.badge case final badge?)
              Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  margin: const EdgeInsets.all(6),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0xB3000000),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    badge,
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _onPhone(BuildContext context) {
    final title = item.title;
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      onTap: () => _open(context),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: width,
                height: width * 1.5,
                child: _picture(context),
              ),
              if (widget.showTitle) ...[
                const SizedBox(height: _gap),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: widget.titleInset),
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        height: 1.25),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Posters in columns, as many as fit.
class SliverPosterGrid extends StatelessWidget {
  const SliverPosterGrid({
    super.key,
    required this.items,
    required this.width,
    this.badges,
    this.menuFor,
    this.onOpen,
  });

  final List<BangumiItem> items;

  /// Small text for each poster's corner.
  final List<String?>? badges;

  /// A small button at the end of each title, [_menuSize] square.
  final Widget Function(int index)? menuFor;
  final ValueChanged<BangumiItem>? onOpen;

  /// The room there is across the page.
  final double width;

  static const _menuSize = 36.0;

  @override
  Widget build(BuildContext context) {
    final gap = isDesktop ? 18.0 : AppDesign.posterSpacing;
    final columns =
        ((width + gap) / ((isDesktop ? 158 : 130) + gap)).ceil().clamp(3, 12);
    final tile = (width - gap * (columns - 1)) / columns;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: isDesktop ? 24 : 14,
        mainAxisExtent: PosterTile.heightFor(context, tile),
      ),
      itemCount: items.length,
      itemBuilder: (_, index) {
        final item = items[index];
        // On a computer it is on the poster, under the mouse.
        final menu = isDesktop ? null : menuFor?.call(index);
        final poster = PosterTile(
          key: ValueKey(item.id),
          item: item,
          width: tile,
          badge: badges?[index],
          titleInset: menu == null ? 0 : _menuSize - 10,
          onTap: onOpen == null ? null : () => onOpen!(item),
        );
        if (isDesktop) {
          return Appear(
            key: ValueKey(item.id),
            order: index % columns,
            child: poster,
          );
        }
        if (menu == null) return poster;
        return Stack(
          children: [
            poster,
            PositionedDirectional(
              top: tile * 1.5,
              end: -4,
              width: _menuSize,
              height: _menuSize,
              child: menu,
            ),
          ],
        );
      },
    );
  }
}
