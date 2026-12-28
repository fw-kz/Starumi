import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_client.dart';

/// Where an episode can play from, when a module has found more than one place.
class StreamPane extends StatelessWidget {
  const StreamPane({super.key, required this.video, required this.onChosen});

  final ModuleVideo video;
  final ValueChanged<ModuleStream> onChosen;

  /// What the one that plays is called.
  String get current => video.nameOf(video.stream);

  @override
  Widget build(BuildContext context) => PanePage(
        title: 'Stream',
        children: [
          PaneHeading(video.module.name),
          PaneSection(
            children: [
              for (final stream in video.streams)
                PaneRow(
                  title: video.nameOf(stream),
                  selected: stream == video.stream,
                  onPressed: () {
                    PaneNavigator.of(context).close();
                    onChosen(stream);
                  },
                ),
            ],
          ),
        ],
      );
}
