import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/pages/player/controller/player_tracks_controller.dart';
import 'package:kazumi/pages/player/pane/subtitle_style_pane.dart';
import 'package:kazumi/utils/platform.dart';

/// Which sound and which subtitles the video plays with.
class TracksPane extends StatelessWidget {
  const TracksPane({
    super.key,
    required this.tracks,
    required this.onChooseFile,
  });

  final PlayerTracksController tracks;

  /// Asks for a file with subtitles.
  final VoidCallback onChooseFile;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: tracks,
        builder: (context, _) => PanePage(
          title: 'Audio and subtitles',
          children: [
            if (tracks.audio.isNotEmpty)
              PaneSection(
                title: 'Audio',
                children: [
                  for (final track in tracks.audio)
                    PaneRow(
                      title: track.name,
                      detail: track.detail,
                      selected: track.id == tracks.audioId,
                      onPressed: () => tracks.chooseAudio(track),
                    ),
                ],
              ),
            PaneSection(
              title: 'Subtitles',
              children: [
                if (tracks.subtitles.isNotEmpty) ...[
                  PaneRow(
                    title: 'Off',
                    selected:
                        tracks.subtitleId == PlayerTracksController.off,
                    onPressed: () => tracks.chooseSubtitles(null),
                  ),
                  for (final track in tracks.subtitles)
                    PaneRow(
                      title: track.name,
                      detail: track.detail,
                      selected: track.id == tracks.subtitleId,
                      onPressed: () => tracks.chooseSubtitles(track),
                    ),
                ],
                PaneRow(
                  title: 'Choose a file',
                  leadsOn: true,
                  onPressed: onChooseFile,
                ),
              ],
            ),
            PaneSection(
              title: 'Additional options',
              children: [
                PaneRow(
                  title: 'Subtitle style',
                  detail: 'Size, colours, outline and shadow',
                  leadsOn: true,
                  onPressed: () => PaneNavigator.of(context)
                      .push(SubtitleStylePage(tracks: tracks)),
                ),
                // Only Ultra has the bars, and only a computer has Ultra.
                if (isDesktop)
                  PaneSwitch(
                    title: 'Subtitles in the bottom bar',
                    detail: tracks.hasBars
                        ? 'Below the picture, on the black bar'
                        : 'Needs Ultra with Cinema bars',
                    value: tracks.isBelowPicture,
                    onChanged: tracks.hasBars ? tracks.putBelowPicture : null,
                  ),
              ],
            ),
          ],
        ),
      );
}
