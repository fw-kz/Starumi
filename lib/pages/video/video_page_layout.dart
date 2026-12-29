import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/utils/platform.dart';

/// Fullscreen fills the available window; rotation belongs to the OS.
class VideoPageLayout extends StatelessWidget {
  const VideoPageLayout({
    super.key,
    required this.fullscreen,
    required this.playerBuilder,
    required this.tabs,
    required this.pane,
  });

  final bool fullscreen;
  final Widget Function(bool fillsWindow) playerBuilder;
  final Widget tabs;

  /// Lies over a player that fills the window.
  final Widget pane;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final fillsWindow =
          // A window can be narrow, but has a player with a list all the same.
          fullscreen ||
              isDesktop ||
              constraints.maxWidth > constraints.maxHeight;
      final page = SafeArea(
        top: !fillsWindow,
        bottom: !fillsWindow,
        left: !fillsWindow,
        right: !fillsWindow,
        child: Stack(
          children: [
            // The list comes first, so that it is drawn before the player. What
            // is drawn after Apple's glass gets a layer of its own wherever a
            // button passes over it on its way in, and the title would blink
            // while iOS puts that layer up.
            Column(
              verticalDirection: VerticalDirection.up,
              children: [
                if (!fillsWindow) Expanded(child: tabs),
                Flexible(
                  key: const ValueKey('player'),
                  flex: fillsWindow ? 1 : 0,
                  child: SizedBox(
                    height: fillsWindow ? double.infinity : null,
                    width: double.infinity,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: playerBuilder(fillsWindow),
                    ),
                  ),
                ),
              ],
            ),
            if (fillsWindow) Positioned.fill(child: pane),
          ],
        ),
      );
      // The clock stands on the black of the video in light mode, too.
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.paddingOf(context).top,
              child: const ColoredBox(color: Colors.black),
            ),
            Positioned.fill(child: page),
          ],
        ),
      );
    });
  }
}
