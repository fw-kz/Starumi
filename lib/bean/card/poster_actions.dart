import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/widget/collect_button.dart';
import 'package:kazumi/bean/widget/hover.dart';
import 'package:kazumi/bean/widget/mouse_help.dart';
import 'package:kazumi/bean/widget/page_motion.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_type.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/utils/theme.dart';

/// What comes over a poster under the mouse: Play in the middle, and the
/// quickest ways into the Library along the bottom.
class PosterActions extends StatefulWidget {
  const PosterActions({
    super.key,
    required this.item,
    required this.isShown,
    required this.onPlay,
    required this.onMenu,
  });

  final BangumiItem item;
  final bool isShown;
  final VoidCallback onPlay;

  /// The menu opened or closed.
  final ValueChanged<bool> onMenu;

  @override
  State<PosterActions> createState() => _PosterActionsState();
}

class _PosterActionsState extends State<PosterActions>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    reverseDuration: const Duration(milliseconds: 180),
  )..addStatusListener((status) {
      // Taken away when it can't be seen, and made when it first can.
      if (status == AnimationStatus.dismissed && mounted) setState(() {});
    });

  @override
  void didUpdateWidget(PosterActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isShown == oldWidget.isShown) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = widget.isShown ? 1 : 0;
    } else if (widget.isShown) {
      _clock.forward();
    } else {
      _clock.reverse();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  Future<void> _toggle(CollectType type) async {
    final library = inject<CollectController>();
    final now = library.getCollectType(widget.item);
    await library.addCollect(widget.item,
        type: now == type.value ? CollectType.none.value : type.value);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.isShown && _clock.isDismissed) return const SizedBox.shrink();
    final type = CollectType.fromValue(
        inject<CollectController>().getCollectType(widget.item));
    return IgnorePointer(
      ignoring: !widget.isShown,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) {
          final way = DeskMotion.glide.transform(_clock.value);
          return Opacity(
            opacity: _clock.value,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppDesign.posterRadius),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x59000000),
                    Color(0x59000000),
                    Color(0xD9000000),
                  ],
                  stops: [0, 0.6, 1],
                ),
              ),
              child: Stack(
                children: [
                  Center(
                    child: Transform.scale(
                      scale: 0.7 + 0.3 * way,
                      child: _Round(
                        label: 'Play',
                        icon: SF.play,
                        size: 50,
                        onPressed: widget.onPlay,
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Transform.translate(
                      offset: Offset(0, 14 * (1 - way)),
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          spacing: 7,
                          children: [
                            for (final (kind, label) in const [
                              (CollectType.planToWatch, 'Plan to watch'),
                              (CollectType.watched, 'Watched'),
                            ])
                              _Round(
                                label: type == kind
                                    ? 'Remove from $label'
                                    : label,
                                icon: kind.icon,
                                isOn: type == kind,
                                onPressed: () => _toggle(kind),
                              ),
                            CollectButton.custom(
                              bangumiItem: widget.item,
                              onOpen: () => widget.onMenu(true),
                              onClose: () => widget.onMenu(false),
                              builder: (context, _, toggle) => _Round(
                                label: 'Library',
                                icon: SF.more,
                                onPressed: toggle,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Round extends StatelessWidget {
  const _Round({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.size = 32,
    this.isOn = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final double size;

  /// The show is in the Library as this.
  final bool isOn;

  @override
  Widget build(BuildContext context) => MouseHelp(
        label: label,
        child: HoverGrow(
          scale: 1.12,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPressed,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOn ? Colors.white : const Color(0xB31C1C1E),
                border: Border.all(color: const Color(0x4DFFFFFF), width: 0.8),
              ),
              child: SFIcon(
                icon,
                size: size * (icon == SF.play ? 0.42 : 0.46),
                color: isOn ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
      );
}
