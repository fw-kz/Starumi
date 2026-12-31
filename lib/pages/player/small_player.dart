import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:window_manager/window_manager.dart';

/// What lies over the video while it plays in a small window on top of the
/// other apps. Everything but the picture waits for the mouse.
class SmallPlayer extends StatefulWidget {
  const SmallPlayer({super.key, required this.playerController});

  final PlayerController playerController;

  @override
  State<SmallPlayer> createState() => _SmallPlayerState();
}

class _SmallPlayerState extends State<SmallPlayer> {
  static const _step = Duration(seconds: 10);

  final _window = AppWindow.instance;
  bool _isShown = true;
  Timer? _hiding;

  PlayerController get _player => widget.playerController;

  @override
  void initState() {
    super.initState();
    _hideSoon();
  }

  @override
  void dispose() {
    _hiding?.cancel();
    super.dispose();
  }

  void _show() {
    if (!_isShown) setState(() => _isShown = true);
    _hideSoon();
  }

  void _hideSoon() {
    _hiding?.cancel();
    _hiding = Timer(const Duration(milliseconds: 1800), _hide);
  }

  void _hide() {
    _hiding?.cancel();
    if (mounted && _isShown) setState(() => _isShown = false);
  }

  Future<void> _close() async {
    await _player.pause();
    await _window.setSmall(false);
    await _window.minimise();
  }

  Widget _button(String label, IconData icon, VoidCallback onPressed,
          {double size = 34}) =>
      Semantics(
        button: true,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0x8C141416),
              ),
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: SFIcon(icon, size: size * 0.5, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => _show(),
        onHover: (_) => _show(),
        onExit: (_) => _hide(),
        cursor: _isShown ? SystemMouseCursors.basic : SystemMouseCursors.none,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Anywhere on the picture moves the window.
          onPanStart: (_) => unawaited(windowManager.startDragging()),
          onDoubleTap: () => unawaited(_window.setSmall(false)),
          child: IgnorePointer(
            ignoring: !_isShown,
            child: AnimatedOpacity(
              opacity: _isShown ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: DecoratedBox(
                decoration: const BoxDecoration(color: Color(0x59000000)),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: 10,
                      top: 10,
                      child: _button('Back to the full player', SF.pipExit,
                          () => unawaited(_window.setSmall(false))),
                    ),
                    Positioned(
                      right: 10,
                      top: 10,
                      child: _button(
                          'Close', SF.close, () => unawaited(_close())),
                    ),
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _button('Back 10 seconds', SF.back10,
                              () => _player.seekBy(-_step)),
                          const SizedBox(width: 14),
                          Observer(
                            builder: (context) {
                              final playing = _player.playback.playing;
                              return _button(
                                playing ? 'Pause' : 'Play',
                                playing ? SF.pause : SF.play,
                                _player.playOrPause,
                                size: 50,
                              );
                            },
                          ),
                          const SizedBox(width: 14),
                          _button('Forward 10 seconds', SF.forward10,
                              () => _player.seekBy(_step)),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Observer(
                        builder: (context) {
                          final whole =
                              _player.playback.duration.inMilliseconds;
                          return LinearProgressIndicator(
                            value: whole <= 0
                                ? 0
                                : (_player.playback.currentPosition
                                            .inMilliseconds /
                                        whole)
                                    .clamp(0.0, 1.0),
                            minHeight: 4,
                            color: Colors.white,
                            backgroundColor: Colors.white24,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
