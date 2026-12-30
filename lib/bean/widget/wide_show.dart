import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/bean/widget/title_logo.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/utils/theme.dart';

/// A show across the width of a window: its wide picture, with its name, what
/// it is about and its buttons at the left.
///
/// The big card on Discover and the top of the show's page both are this on a
/// computer, where the tall picture they have on a phone would be cut to a
/// strip.
class WideShow extends StatelessWidget {
  const WideShow({
    super.key,
    required this.item,
    required this.line,
    required this.buttons,
    this.top = 0,
    this.fades = false,
  });

  final BangumiItem item;

  /// A few words under the name.
  final String line;
  final List<Widget> buttons;

  /// What the page has over the picture.
  final double top;

  /// Whether the picture melts into the page below it.
  final bool fades;

  static const _posterShape = 1.42;

  @override
  Widget build(BuildContext context) {
    final cover = item.images['large'] ?? '';
    final banner = item.images['banner'] ?? '';
    return LayoutBuilder(
      builder: (context, box) {
        final size = box.biggest;
        final inset = fades ? 40.0 : 32.0;
        final free = size.height - top;
        final posterHeight = (free - 2 * inset).clamp(0.0, 400.0);
        // With a wide picture of its own the show needs no poster on the card.
        final hasPoster =
            size.width > 760 &&
            posterHeight > 160 &&
            cover.isNotEmpty &&
            (fades || banner.isEmpty);
        final summary = item.summary.replaceAll(RegExp(r'\s+'), ' ').trim();
        return Stack(
          fit: StackFit.expand,
          children: [
            _arriving(
              _fade(
                Stack(
                  fit: StackFit.expand,
                  children: [
                    // The cover is upright, so only its colours fit here. The
                    // wide picture comes over them.
                    banner.isEmpty
                        ? _colours(cover, size)
                        : NetworkImgLayer(
                            src: banner,
                            width: size.width,
                            height: size.height,
                            borderRadius: BorderRadius.zero,
                            placeholder: _colours(cover, size),
                            fadeInDuration: const Duration(milliseconds: 450),
                            fadeOutDuration: const Duration(milliseconds: 900),
                          ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xE0000000),
                            Color(0xBF000000),
                            Color(0x33000000),
                            Color(0x00000000),
                          ],
                          stops: [0, 0.38, 0.74, 1],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (hasPoster)
              Positioned(
                right: inset + 12,
                top: top + (free - posterHeight) / 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x80000000),
                        blurRadius: 34,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: _target(
                    NetworkImgLayer(
                      src: cover,
                      width: posterHeight / _posterShape,
                      height: posterHeight,
                      borderRadius: BorderRadius.circular(16),
                      placeholder: fades ? const SizedBox.expand() : null,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: fades
                  ? AppDesign.pageInset + MediaQuery.paddingOf(context).left
                  : inset,
              bottom: fades ? 22 : inset,
              top: top,
              width:
                  (size.width -
                          2 * inset -
                          (hasPoster ? posterHeight / _posterShape + 40 : 0))
                      .clamp(200.0, 620.0),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: _step(1, TitleLogo(item: item, atLeft: true)),
                    ),
                  ),
                  if (line.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _step(
                      2,
                      Text(
                        line,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xE6FFFFFF),
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  // The page has it in full right below.
                  if (summary.isNotEmpty && !fades && free > 300) ...[
                    const SizedBox(height: 10),
                    Text(
                      summary,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xCCFFFFFF),
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  _step(
                    3,
                    Row(
                      children: [
                        for (final button in buttons) ...[
                          button,
                          const SizedBox(width: 12),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  /// On its own page the poster comes flying from the card that was pressed.
  Widget _target(Widget poster) =>
      fades ? ZoomTarget(radius: 16, child: poster) : poster;

  Widget _arriving(Widget picture) =>
      fades ? ArriveBack(child: picture) : picture;

  Widget _step(int step, Widget child) =>
      fades ? Arrive(step: step, child: child) : child;

  Widget _colours(String cover, Size size) => ClipRect(
    child: ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 38, sigmaY: 38),
      child: Transform.scale(scale: 1.2, child: _picture(cover, size)),
    ),
  );

  Widget _picture(String src, Size size) => NetworkImgLayer(
    src: src,
    width: size.width,
    height: size.height,
    borderRadius: BorderRadius.zero,
  );

  Widget _fade(Widget picture) => !fades
      ? picture
      : ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Colors.white, Color(0x00FFFFFF)],
            stops: [0, 0.55, 1],
          ).createShader(bounds),
          child: picture,
        );
}
