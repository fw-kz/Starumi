import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/pages/player/controller/player_super_resolution.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/services/storage/storage.dart';

/// How sharp the picture is.
class UpscalingPane extends StatefulWidget {
  const UpscalingPane({super.key, required this.playerController});

  final PlayerController playerController;

  @override
  State<UpscalingPane> createState() => _UpscalingPaneState();
}

class _UpscalingPaneState extends State<UpscalingPane> {
  /// What the last choice led to.
  String? _result;

  PlayerController get _player => widget.playerController;

  Future<void> _choose(SuperResolutionMode mode) async {
    unawaited(HapticFeedback.selectionClick());
    final screen = View.of(context).physicalSize;
    setState(() => _result = null);
    await GStorage.putSetting(
      SettingsKeys.defaultSuperResolutionMode,
      mode.storageValue,
    );
    await _player.setShader(mode);
    final result = await _player.playback.describeUpscaling(screen);
    if (!mounted || _player.playback.superResolutionMode != mode) return;
    setState(() => _result = result);
  }

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          final mode = _player.playback.superResolutionMode;
          return PanePage(
            title: 'Upscaling',
            children: [
              PaneSection(
                children: [
                  for (final level in SuperResolutionMode.offered)
                    PaneRow(
                      title: level.label,
                      note: level.description,
                      selected: level == mode,
                      onPressed: () => _choose(level),
                    ),
                ],
              ),
              AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: _result == null
                    ? const SizedBox(width: double.infinity)
                    : PaneNote(_result!),
              ),
            ],
          );
        },
      );
}
