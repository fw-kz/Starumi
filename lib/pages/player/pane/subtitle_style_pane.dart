import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/player/controller/player_tracks_controller.dart';
import 'package:kazumi/services/player/subtitle_style.dart';

/// How the subtitles look. The video behind the pane shows each change.
class SubtitleStylePage extends StatelessWidget {
  const SubtitleStylePage({super.key, required this.tracks});

  final PlayerTracksController tracks;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: tracks,
    builder: (context, _) {
      final style = tracks.style;
      void set(SubtitleStyle next) => tracks.showStyle(next);
      PaneSlider percent(
        String title,
        int value,
        int max,
        SubtitleStyle Function(int value) changed, {
        int min = 0,
        double? rest,
      }) => PaneSlider(
        title: title,
        value: value.toDouble(),
        min: min.toDouble(),
        max: max.toDouble(),
        step: 1,
        rest: rest,
        label: (value) => '${value.round()}%',
        onChanged: (value) => set(changed(value.round())),
        onChangeEnd: tracks.keepStyle,
      );
      PaneSlider length(
        String title,
        double value,
        double max,
        SubtitleStyle Function(double value) changed,
      ) => PaneSlider(
        title: title,
        value: value,
        min: 0,
        max: max,
        step: 0.1,
        label: (value) => value.toStringAsFixed(1),
        onChanged: (value) => set(changed(value)),
        onChangeEnd: tracks.keepStyle,
      );
      _Colours colours(
        String title,
        Color chosen,
        SubtitleStyle Function(Color colour) changed,
      ) => _Colours(
        title: title,
        chosen: chosen,
        onChosen: (colour) {
          set(changed(colour));
          tracks.keepStyle();
        },
      );
      return PanePage(
        title: 'Subtitle style',
        actions: [
          if (style != const SubtitleStyle())
            PaneButton(
              icon: SF.reset,
              label: 'Back to how they were',
              onPressed: () {
                set(const SubtitleStyle());
                tracks.keepStyle();
              },
            ),
        ],
        children: [
          _Looks(
            style: style,
            onChosen: (look) {
              HapticFeedback.selectionClick();
              set(style.dressedAs(look));
              tracks.keepStyle();
            },
          ),
          PaneSection(
            title: 'Text',
            children: [
              percent(
                'Size',
                style.size,
                200,
                (value) => style.copyWith(size: value),
                min: 50,
                rest: 100,
              ),
              percent(
                'Height',
                style.height,
                SubtitleStyle.maxHeight,
                (value) => style.copyWith(height: value),
              ),
              colours(
                'Colour',
                style.colour,
                (colour) => style.copyWith(colour: colour),
              ),
              PaneSwitch(
                title: 'Bold',
                value: style.isBold,
                onChanged: (value) {
                  set(style.copyWith(isBold: value));
                  tracks.keepStyle();
                },
              ),
            ],
          ),
          if (!style.hasBox) ...[
            PaneSection(
              title: 'Outline',
              children: [
                length(
                  'Thickness',
                  style.outline,
                  SubtitleStyle.maxOutline,
                  (value) => style.copyWith(outline: value),
                ),
                colours(
                  'Colour',
                  style.outlineColour,
                  (colour) => style.copyWith(outlineColour: colour),
                ),
              ],
            ),
            PaneSection(
              title: 'Shadow',
              children: [
                length(
                  'Distance',
                  style.shadow,
                  SubtitleStyle.maxShadow,
                  (value) => style.copyWith(shadow: value),
                ),
                length(
                  'Softness',
                  style.softness,
                  SubtitleStyle.maxSoftness,
                  (value) => style.copyWith(softness: value),
                ),
                percent(
                  'Strength',
                  style.shadowStrength,
                  100,
                  (value) => style.copyWith(shadowStrength: value),
                ),
                colours(
                  'Colour',
                  style.shadowColour,
                  (colour) => style.copyWith(shadowColour: colour),
                ),
              ],
            ),
          ],
          PaneSection(
            title: 'Box',
            children: [
              PaneSwitch(
                title: 'Box behind the words',
                detail: 'Replaces the outline and shadow',
                value: style.hasBox,
                onChanged: (value) {
                  set(style.copyWith(hasBox: value));
                  tracks.keepStyle();
                },
              ),
              if (style.hasBox) ...[
                percent(
                  'Strength',
                  style.boxStrength,
                  100,
                  (value) => style.copyWith(boxStrength: value),
                ),
                colours(
                  'Colour',
                  style.boxColour,
                  (colour) => style.copyWith(boxColour: colour),
                ),
              ],
            ],
          ),
          PaneSection(
            title: 'More',
            children: [
              PaneSwitch(
                title: 'Change styled subtitles too',
                detail: 'Signs in the picture stay as they are',
                value: style.changesStyled,
                onChanged: (value) {
                  set(style.copyWith(changesStyled: value));
                  tracks.keepStyle();
                },
              ),
              PaneSwitch(
                title: 'Move up for the buttons',
                detail: 'While the player shows its controls',
                value: style.movesUp,
                onChanged: (value) {
                  set(style.copyWith(movesUp: value));
                  tracks.keepStyle();
                },
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Ready-made ones, each written in itself.
class _Looks extends StatelessWidget {
  const _Looks({required this.style, required this.onChosen});

  final SubtitleStyle style;
  final ValueChanged<SubtitleStyle> onChosen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 84,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        children: [
          for (final (:name, style: look) in SubtitleStyle.looks)
            Semantics(
              button: true,
              selected: style.looksLike(look),
              label: name,
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChosen(look),
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Column(
                    children: [
                      Container(
                        width: 74,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF5B7FA8), Color(0xFF8E6E9E)],
                          ),
                          border: Border.all(
                            width: 2.5,
                            color: style.looksLike(look)
                                ? Colors.white
                                : Colors.transparent,
                          ),
                        ),
                        child: StyledWords('Aa', style: look),
                      ),
                      const SizedBox(height: 4),
                      Text(name, style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Words as the player would draw them, near enough.
class StyledWords extends StatelessWidget {
  const StyledWords(this.text, {super.key, required this.style});

  final String text;
  final SubtitleStyle style;

  static const _size = 22.0;
  // The sizes are for letters of 42.
  static const _scale = _size / 42 * 1.3;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.titleMedium!.copyWith(
      fontSize: _size,
      height: 1.1,
      fontWeight: style.isBold ? FontWeight.w700 : FontWeight.w500,
    );
    if (style.hasBox) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: style.boxColour.withValues(alpha: style.boxStrength / 100),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Text(text, style: base.copyWith(color: style.colour)),
        ),
      );
    }
    final far = style.shadow * _scale;
    final soft = style.softness * _scale;
    return Stack(
      children: [
        Text(
          text,
          style: base.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeJoin = StrokeJoin.round
              ..strokeWidth = style.outline * 2 * _scale
              ..color = style.outlineColour.withValues(
                alpha: style.outline > 0 ? 1 : 0,
              )
              ..maskFilter = soft > 0
                  ? MaskFilter.blur(BlurStyle.normal, soft / 2)
                  : null,
            shadows: [
              if (style.shadow > 0)
                Shadow(
                  color: style.shadowColour.withValues(
                    alpha: style.shadowStrength / 100,
                  ),
                  offset: Offset(far, far),
                  blurRadius: soft,
                ),
            ],
          ),
        ),
        Text(text, style: base.copyWith(color: style.colour)),
      ],
    );
  }
}

/// A title above a row of round colours.
class _Colours extends StatelessWidget {
  const _Colours({
    required this.title,
    required this.chosen,
    required this.onChosen,
  });

  final String title;
  final Color chosen;
  final ValueChanged<Color> onChosen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.bodyLarge),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final (:name, :colour) in SubtitleStyle.colours)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: colour == chosen,
                  label: '$title, $name',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChosen(colour);
                    },
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Container(
                          width: 25,
                          height: 25,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colour,
                            border: Border.all(color: Colors.white30),
                          ),
                          child: colour == chosen
                              ? Center(
                                  child: SFIcon(
                                    SF.check,
                                    size: 14,
                                    color: colour.computeLuminance() > 0.35
                                        ? Colors.black
                                        : Colors.white,
                                  ),
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );
}
