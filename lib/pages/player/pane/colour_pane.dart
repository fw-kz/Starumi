import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/coloured.dart';
import 'package:kazumi/bean/widget/connected_button_group.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/own_looks.dart';
import 'package:kazumi/utils/platform.dart';

/// The colours of the picture: a look to begin with, how much of it there is,
/// and everything that can be changed about it.
class ColourPane extends StatefulWidget {
  const ColourPane({super.key, required this.playerController});

  final PlayerController playerController;

  @override
  State<ColourPane> createState() => _ColourPaneState();
}

class _ColourPaneState extends State<ColourPane> {
  PlayerController get _player => widget.playerController;
  ColourLook get _look => _player.panel.colour;

  final _looks = OwnLooks.instance;
  List<OwnLook> get _own => _looks.all;

  void _set(ColourLook look) {
    _player.panel.colour = look;
    unawaited(_player.keepColours());
  }

  Future<void> _keepOwn(List<OwnLook> looks) => _looks.keep(looks);

  Future<void> _export(OwnLook own) async {
    try {
      // As it is on the screen.
      final saved = await _looks
          .export(own.copyWith(strength: math.max(1, _look.strength)));
      if (saved) KazumiDialog.showToast(message: '${own.name} saved');
    } catch (e) {
      KazumiLogger().w('ColourPane: failed to export a look', error: e);
      KazumiDialog.showToast(message: 'Couldn\'t save the look');
    }
  }

  Future<void> _import() async {
    try {
      final look = await _looks.import();
      if (look == null || !mounted) return;
      _set(look.look);
      KazumiDialog.showToast(message: '${look.name} added');
    } on FormatException {
      KazumiDialog.showToast(message: 'This file isn\'t a Starumi look');
    } catch (e) {
      KazumiLogger().w('ColourPane: failed to import a look', error: e);
      KazumiDialog.showToast(message: 'Couldn\'t read the file');
    }
  }

  /// What is on the screen as a grade of its own, with the strength in it.
  Future<void> _save() async {
    final name = await askText(
      title: 'Save as my look',
      message: 'It appears after the other looks.',
      current: 'My look ${_own.length + 1}',
    );
    if (name == null || !mounted) return;
    final saved = OwnLook(
      id: 'own${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      grade: _look.grade,
    );
    await _keepOwn([..._own, saved]);
    _set(saved.look.copyWith(strength: _look.strength));
  }

  Future<void> _update(OwnLook own) async {
    final next = own.copyWith(grade: _look.grade, strength: 100);
    await _keepOwn([for (final look in _own) look.id == own.id ? next : look]);
    _set(next.look.copyWith(strength: _look.strength));
    KazumiDialog.showToast(message: '${own.name} updated');
  }

  Future<void> _rename(OwnLook own) async {
    final name = await askText(title: 'Rename look', current: own.name);
    if (name == null || !mounted) return;
    await _keepOwn([
      for (final look in _own)
        look.id == own.id
            ? own.copyWith(name: name)
            : look,
    ]);
  }

  Future<void> _delete(OwnLook own) async {
    final sure = await askFirst(
      null,
      title: 'Delete ${own.name}?',
      message: 'Shows that use it keep their colours.',
      action: 'Delete',
      isDestructive: true,
    );
    if (!sure || !mounted) return;
    await _keepOwn([
      for (final look in _own)
        if (look.id != own.id) look,
    ]);
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _looks, builder: (_, _) => _page());

  Widget _page() => Observer(
        builder: (context) {
          final look = _look;
          final own =
              _own.where((own) => own.id == look.source).firstOrNull;
          final navigator = PaneNavigator.of(context);
          final grade = look.grade, base = look.base;
          PaneRow page(String title, bool isChanged, Widget page) => PaneRow(
                title: title,
                note: isChanged ? 'Changed' : null,
                leadsOn: true,
                onPressed: () => navigator.push(page),
              );
          return PanePage(
            title: 'Colour',
            actions: [_Compare(playerController: _player)],
            children: [
              _Looks(
                playerController: _player,
                own: _own,
                selected: look.source,
                onSelected: (chosen) {
                  HapticFeedback.selectionClick();
                  _set(chosen);
                },
              ),
              const SizedBox(height: 10),
              PaneSection(
                children: [
                  if (grade != ColourGrade.none)
                    PaneSlider(
                      title: 'Strength',
                      value: look.strength.toDouble(),
                      min: 0,
                      max: 100,
                      step: 1,
                      label: (value) => '${value.round()}%',
                      onChanged: (value) => _player.panel.colour =
                          look.copyWith(strength: value.round()),
                      onChangeEnd: () => unawaited(_player.keepColours()),
                    ),
                  page(
                    'Light',
                    !grade.sameControls(base, ColourControl.light),
                    _ControlsPage(
                      playerController: _player,
                      title: 'Light',
                      controls: ColourControl.light,
                    ),
                  ),
                  page(
                    'Colour balance',
                    !grade.sameControls(base, ColourControl.colour),
                    _ControlsPage(
                      playerController: _player,
                      title: 'Colour balance',
                      controls: ColourControl.colour,
                    ),
                  ),
                  page('Colour by colour', !grade.sameBands(base),
                      _BandsPage(playerController: _player)),
                  page('Curves', !grade.sameCurves(base),
                      _CurvesPage(playerController: _player)),
                  page(
                    'Effects',
                    !grade.sameControls(base, ColourControl.effects),
                    _ControlsPage(
                      playerController: _player,
                      title: 'Effects',
                      controls: ColourControl.effects,
                    ),
                  ),
                ],
              ),
              PaneSection(
                children: [
                  PaneRow(
                    title: 'Only for this show',
                    trailing: ExcludeSemantics(
                      child: CupertinoSwitch(
                        value: _player.hasOwnColours,
                        onChanged: (value) => unawaited(_setOwn(value)),
                      ),
                    ),
                    onPressed: () => unawaited(_setOwn(!_player.hasOwnColours)),
                  ),
                ],
              ),
              if (look.isAdjusted || own != null)
                PaneSection(
                  children: [
                    if (look.isAdjusted)
                      PaneRow(
                        title: 'Undo changes',
                        onPressed: () => _set(look.reset()),
                      ),
                    if (own != null && grade != own.grade)
                      PaneRow(
                        title: 'Update ${own.name}',
                        onPressed: () => unawaited(_update(own)),
                      ),
                    if (grade != base)
                      PaneRow(
                        title: 'Save as my look',
                        onPressed: () => unawaited(_save()),
                      ),
                    if (own != null) ...[
                      PaneRow(
                        title: isDesktop ? 'Save as a file' : 'Share look',
                        onPressed: () => unawaited(_export(own)),
                      ),
                      PaneRow(
                        title: 'Rename',
                        onPressed: () => unawaited(_rename(own)),
                      ),
                      PaneRow(
                        title: 'Delete look',
                        onPressed: () => unawaited(_delete(own)),
                      ),
                    ],
                  ],
                ),
              PaneSection(
                children: [
                  PaneRow(
                    title: 'Import a look',
                    detail: 'A .starlook file from someone else',
                    onPressed: () => unawaited(_import()),
                  ),
                ],
              ),
            ],
          );
        },
      );

  Future<void> _setOwn(bool value) async {
    await _player.setOwnColours(value);
    if (mounted) setState(() {});
  }
}

/// Shows the picture as it is for as long as a finger is on it.
class _Compare extends StatefulWidget {
  const _Compare({required this.playerController});

  final PlayerController playerController;

  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  void _show(bool original) =>
      widget.playerController.showsOriginal.value = original;

  @override
  void dispose() {
    // The picture is being built as well, and can't be told in between.
    final shows = widget.playerController.showsOriginal;
    if (shows.value) scheduleMicrotask(() => shows.value = false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _show(true),
        onPointerUp: (_) => _show(false),
        onPointerCancel: (_) => _show(false),
        child: PaneButton(
          icon: SF.contrast,
          label: 'Hold to see the original',
          onPressed: () {},
        ),
      );
}

/// A page of sliders.
class _ControlsPage extends StatelessWidget {
  const _ControlsPage({
    required this.playerController,
    required this.title,
    required this.controls,
  });

  final PlayerController playerController;
  final String title;
  final List<ColourControl> controls;

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          final look = playerController.panel.colour;
          return PanePage(
            title: title,
            actions: [
              _Compare(playerController: playerController),
              if (!look.grade.sameControls(look.base, controls))
                _Reset(
                  playerController: playerController,
                  grade: look.grade.reset(look.base, controls),
                ),
            ],
            children: [
              PaneSection(
                children: [
                  for (final control in controls)
                    _GradeSlider(
                      playerController: playerController,
                      title: control.label,
                      value: look.grade[control],
                      min: control.min,
                      changed: (value) => look.grade.set(control, value),
                    ),
                ],
              ),
            ],
          );
        },
      );
}

class _GradeSlider extends StatelessWidget {
  const _GradeSlider({
    required this.playerController,
    required this.title,
    required this.value,
    required this.changed,
    this.min = -ColourGrade.range,
  });

  final PlayerController playerController;
  final String title;
  final int value;
  final int min;
  final ColourGrade Function(int value) changed;

  @override
  Widget build(BuildContext context) => PaneSlider(
        title: title,
        value: value.toDouble(),
        min: min.toDouble(),
        max: ColourGrade.range.toDouble(),
        step: 1,
        origin: 0,
        rest: 0,
        label: (value) => value > 0 && min < 0
            ? '+${value.round()}'
            : '${value.round()}',
        onChanged: (value) => playerController.panel.colour = playerController
            .panel.colour
            .copyWith(grade: changed(value.round())),
        onChangeEnd: () => unawaited(playerController.keepColours()),
      );
}

class _Reset extends StatelessWidget {
  const _Reset({required this.playerController, required this.grade});

  final PlayerController playerController;
  final ColourGrade grade;

  @override
  Widget build(BuildContext context) => PaneButton(
        icon: SF.reset,
        label: 'Reset',
        onPressed: () {
          playerController.panel.colour =
              playerController.panel.colour.copyWith(grade: grade);
          unawaited(playerController.keepColours());
        },
      );
}

/// Each of eight colours on its own.
class _BandsPage extends StatefulWidget {
  const _BandsPage({required this.playerController});

  final PlayerController playerController;

  @override
  State<_BandsPage> createState() => _BandsPageState();
}

class _BandsPageState extends State<_BandsPage> {
  ColourBand _band = ColourBand.orange;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Observer(
      builder: (context) {
        final player = widget.playerController;
        final look = player.panel.colour;
        return PanePage(
          title: 'Colour by colour',
          actions: [
            _Compare(playerController: player),
            if (!look.grade.sameBands(look.base))
              _Reset(
                playerController: player,
                grade: look.grade.resetBands(look.base),
              ),
          ],
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Row(
                children: [
                  for (final band in ColourBand.values)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: band == _band,
                        inMutuallyExclusiveGroup: true,
                        label: band.label,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _band = band);
                          },
                          child: SizedBox(
                            height: 44,
                            child: Center(
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: 32,
                                height: 32,
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    width: 2,
                                    color: band == _band
                                        ? colors.onSurface
                                        : Colors.transparent,
                                  ),
                                ),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _colourOf(band),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            PaneSection(
              title: _band.label,
              children: [
                for (final control in BandControl.values)
                  _GradeSlider(
                    playerController: player,
                    title: control.label,
                    value: look.grade.band(_band, control),
                    changed: (value) =>
                        look.grade.setBand(_band, control, value),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }

  static Color _colourOf(ColourBand band) =>
      HSLColor.fromAHSL(1, band.hue, 0.85, 0.6).toColor();
}

/// How bright each shade becomes, for all colours or for one.
class _CurvesPage extends StatefulWidget {
  const _CurvesPage({required this.playerController});

  final PlayerController playerController;

  @override
  State<_CurvesPage> createState() => _CurvesPageState();
}

class _CurvesPageState extends State<_CurvesPage> {
  ColourChannel _channel = ColourChannel.all;

  /// The point under the finger.
  int? _held;

  PlayerController get _player => widget.playerController;

  void _move(Offset at, Size size) {
    final held = _held;
    if (held == null) return;
    final value = (100 * (1 - at.dy / size.height)).round();
    final look = _player.panel.colour;
    _player.panel.colour =
        look.copyWith(grade: look.grade.setCurve(_channel, held, value));
  }

  void _nudge(int point, int by) {
    final look = _player.panel.colour;
    _player.panel.colour = look.copyWith(
        grade: look.grade.setCurve(
            _channel, point, look.grade.curve(_channel)[point] + by));
    unawaited(_player.keepColours());
  }

  void _release() {
    if (_held == null) return;
    setState(() => _held = null);
    unawaited(_player.keepColours());
  }

  static const _shades = ['Black', 'Shadows', 'Middle', 'Highlights', 'White'];

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          final look = _player.panel.colour;
          final points = look.grade.curve(_channel);
          return PanePage(
            title: 'Curves',
            actions: [
              _Compare(playerController: _player),
              if (!look.grade.sameCurves(look.base))
                _Reset(
                  playerController: _player,
                  grade: look.grade.resetCurves(look.base),
                ),
            ],
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                child: ConnectedButtonGroup<ColourChannel>(
                  segments: [
                    for (final channel in ColourChannel.values)
                      ButtonSegment(
                          value: channel, label: Text(channel.label)),
                  ],
                  selected: _channel,
                  onSelected: (channel) => setState(() => _channel = channel),
                ),
              ),
              Padding(
                // The outer points stay under a finger beside the edge.
                padding: const EdgeInsets.fromLTRB(30, 4, 30, 16),
                child: AspectRatio(
                  aspectRatio: 1.45,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final size = box.biggest;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        dragStartBehavior: DragStartBehavior.down,
                        onPanStart: (details) {
                          final x = details.localPosition.dx / size.width;
                          setState(() => _held = (x * (points.length - 1))
                              .round()
                              .clamp(0, points.length - 1));
                          HapticFeedback.selectionClick();
                          _move(details.localPosition, size);
                        },
                        onPanUpdate: (details) =>
                            _move(details.localPosition, size),
                        onPanEnd: (_) => _release(),
                        onPanCancel: _release,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: CustomPaint(
                                painter: _CurvePainter(
                                  points: points,
                                  held: _held,
                                  color: switch (_channel) {
                                    ColourChannel.all => Theme.of(context)
                                        .colorScheme
                                        .onSurface,
                                    ColourChannel.red =>
                                      const Color(0xFFFF6961),
                                    ColourChannel.green =>
                                      const Color(0xFF5DDC78),
                                    ColourChannel.blue =>
                                      const Color(0xFF6CB4FF),
                                  },
                                  grid: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                ),
                              ),
                            ),
                            // VoiceOver moves each point by itself.
                            Positioned.fill(
                              child: Row(
                                children: [
                                  for (final (i, point) in points.indexed)
                                    Expanded(
                                      child: Semantics(
                                        slider: true,
                                        label: _shades[i],
                                        value: '$point%',
                                        increasedValue:
                                            '${math.min(point + 5, 100)}%',
                                        decreasedValue:
                                            '${math.max(point - 5, 0)}%',
                                        onIncrease: () => _nudge(i, 5),
                                        onDecrease: () => _nudge(i, -5),
                                        child: const SizedBox.expand(),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      );
}

class _CurvePainter extends CustomPainter {
  const _CurvePainter({
    required this.points,
    required this.held,
    required this.color,
    required this.grid,
  });

  final List<int> points;
  final int? held;
  final Color color;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(8), const Radius.circular(18));
    canvas.drawRRect(
        frame, Paint()..color = color.withValues(alpha: 0.06));
    final thin = Paint()
      ..color = grid
      ..strokeWidth = 0.5;
    for (var i = 1; i < 4; i++) {
      final x = size.width * i / 4, y = size.height * i / 4;
      canvas
        ..drawLine(Offset(x, 0), Offset(x, size.height), thin)
        ..drawLine(Offset(0, y), Offset(size.width, y), thin);
    }
    canvas.drawLine(Offset(0, size.height), Offset(size.width, 0), thin);
    final curve = curveThrough(points);
    final path = Path();
    for (var i = 0; i <= 64; i++) {
      final x = i / 64;
      final at = Offset(x * size.width, (1 - curve(x)) * size.height);
      i == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    for (final (i, point) in points.indexed) {
      final at = Offset(size.width * i / (points.length - 1),
          size.height * (1 - point / 100));
      canvas
        ..drawCircle(at, i == held ? 12 : 8.5, Paint()..color = Colors.white)
        ..drawCircle(at, i == held ? 8.5 : 5.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.points != points || old.held != held || old.color != color;
}

/// The picture on the screen in each of the looks.
class _Looks extends StatefulWidget {
  const _Looks({
    required this.playerController,
    required this.own,
    required this.selected,
    required this.onSelected,
  });

  final PlayerController playerController;
  final List<OwnLook> own;

  /// The [ColourLook.source] of the chosen one.
  final String selected;
  final ValueChanged<ColourLook> onSelected;

  @override
  State<_Looks> createState() => _LooksState();
}

class _LooksState extends State<_Looks> {
  static const _size = 74.0;
  static const _gap = 10.0;
  static const _inset = 16.0;

  ui.Image? _picture;
  ScrollController? _scroll;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final picture = await widget.playerController.playback.smallPicture(
      // Three times as sharp as a point, for the finest screens.
      height: (_size * 3).round(),
    );
    if (!mounted) {
      picture?.dispose();
      return;
    }
    setState(() => _picture = picture);
  }

  @override
  void dispose() {
    _picture?.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  List<(String, ColourLook)> get _all => [
        for (final preset in ColourPreset.values) (preset.label, preset.look),
        for (final own in widget.own) (own.name, own.look),
      ];

  /// Brings the chosen one into view, with others on both sides.
  ScrollController _controllerFor(
          double width, List<(String, ColourLook)> all) =>
      _scroll ??= ScrollController(
        initialScrollOffset:
            (all.indexWhere((look) => look.$2.source == widget.selected) *
                        (_size + _gap) -
                    (width - _size) / 2 +
                    _inset)
                .clamp(
          0.0,
          math.max(0.0,
              all.length * (_size + _gap) - _gap + 2 * _inset - width),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = MediaQuery.textScalerOf(context).scale(18);
    final all = _all;
    return SizedBox(
      height: _size + 12 + text,
      child: LayoutBuilder(
        builder: (context, constraints) => ListView.separated(
          controller: _controllerFor(constraints.maxWidth, all),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: _inset),
          itemCount: all.length,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (context, index) {
            final (label, look) = all[index];
            final chosen = look.source == widget.selected;
            return Semantics(
              button: true,
              selected: chosen,
              inMutuallyExclusiveGroup: true,
              label: label,
              excludeSemantics: true,
              onTap: () => widget.onSelected(look),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onSelected(look),
                child: SizedBox(
                  width: _size,
                  child: Column(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: _size,
                        height: _size,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(19),
                          border: Border.all(
                            color:
                                chosen ? colors.primary : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: _sample(look),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: chosen
                              ? colors.onSurface
                              : colors.onSurface.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _sample(ColourLook look) => Coloured(
        look: look,
        isSample: true,
        child: _picture == null
            // Sky, skin and leaves, until there is a picture to show.
            ? const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF5B8FC7),
                      Color(0xFFE3B08F),
                      Color(0xFF5E8A5A),
                    ],
                  ),
                ),
                child: SizedBox.expand(),
              )
            : RawImage(
                image: _picture,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                filterQuality: FilterQuality.medium,
              ),
      );
}
