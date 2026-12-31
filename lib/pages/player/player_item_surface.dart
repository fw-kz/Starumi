import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/coloured.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/services/player/colour_look.dart';

class PlayerItemSurface extends StatefulWidget {
  const PlayerItemSurface({
    super.key,
    required this.playerController,
  });

  final PlayerController playerController;

  @override
  State<PlayerItemSurface> createState() => _PlayerItemSurfaceState();
}

class _PlayerItemSurfaceState extends State<PlayerItemSurface> {
  @override
  Widget build(BuildContext context) {
    final playerController = widget.playerController;
    return Observer(builder: (context) {
      if (playerController.playback.loading ||
          playerController.playback.videoController == null) {
        return Container(
          color: Colors.black,
          child: const Center(
            child: LoadingIndicator(color: Colors.white),
          ),
        );
      }

      final aspectRatioMode = playerController.panel.aspectRatioMode;
      final look = playerController.panel.colour;
      final video = LayoutBuilder(builder: (context, box) {
        playerController.playback.showVideoIn(
          box.biggest * MediaQuery.devicePixelRatioOf(context),
          aspectRatioMode.fit,
        );
        final controller = playerController.playback.videoController!;
        return ValueListenableBuilder(
          valueListenable: controller.rect,
          builder: (context, frame, _) => Video(
            controller: controller,
            controls: NoVideoControls,
            pauseUponEnteringBackgroundMode: false,
            // Black only hides the empty picture before the first frame. The
            // player behind it is black already, whatever the colours are.
            fill: frame == null || frame.width <= 1
                ? Colors.black
                : Colors.transparent,
            fit: aspectRatioMode.fit,
          ),
        );
      });

      final frameAspectRatio = aspectRatioMode.frameAspectRatio;
      return ValueListenableBuilder(
        valueListenable: playerController.showsOriginal,
        builder: (context, showsOriginal, child) {
          final shown = showsOriginal ? ColourLook.original : look;
          final playback = playerController.playback;
          playback.showColour(shown);
          return playback.drawsColours
              ? child!
              : Coloured(look: shown, child: child!);
        },
        child: frameAspectRatio == null
            ? video
            : AspectRatio(aspectRatio: frameAspectRatio, child: video),
      );
    });
  }
}
