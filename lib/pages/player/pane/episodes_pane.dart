import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/episode_range_strip.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/services/storage/storage.dart';

/// The videos of the show, opened at the one that plays. It is a pane over the
/// picture and what is below it on a phone held upright.
class EpisodesPane extends StatefulWidget {
  const EpisodesPane({
    super.key,
    required this.title,
    required this.videos,
    required this.nameOf,
    required this.playing,
    required this.onSelected,
    required this.onAdd,
  });

  final String title;

  /// In the order of the episodes.
  final List<ShowVideo> videos;

  /// The name of an episode, empty without one.
  final String Function(int episode) nameOf;

  /// The number of an episode.
  final int playing;
  final ValueChanged<int> onSelected;
  final VoidCallback onAdd;

  @override
  State<EpisodesPane> createState() => _EpisodesPaneState();
}

class _EpisodesPaneState extends State<EpisodesPane> {
  static const _tileGap = 8.0;
  static const _rangesHeight = 46.0;

  late int _range = _ranges.indexOf(_playing + 1);
  bool _grid = GStorage.getSetting(SettingsKeys.episodeGrid);
  ScrollController? _scroll;

  /// Where the video that plays is in the list, or -1.
  int get _playing =>
      widget.videos.indexWhere((video) => video.number == widget.playing);
  EpisodeRanges get _ranges => EpisodeRanges(widget.videos.length);

  /// Counted from 1.
  EpisodeRange get _shown => _ranges.boundsOf(_range);
  int get _shownCount => _shown.end - _shown.start + 1;

  double _scaled(double size) => MediaQuery.textScalerOf(context).scale(size);
  double get _rowHeight => math.max(PaneRow.minHeight, _scaled(22) + 12);
  double get _headingHeight => _scaled(22) + 8;
  int get _columns => math.max(1, (5 / (_scaled(15) / 15)).round());

  /// How far to scroll for the episode that plays, with the one before it in
  /// view as well. The top is best for as long as it shows both.
  double _offsetOfPlaying(double height) {
    final index = _playing + 1 - _shown.start;
    if (index <= 0 || index >= _shownCount) return 0;
    final above = _headingHeight + (_ranges.hasRanges ? _rangesHeight : 0);
    final row = _grid ? index ~/ _columns : index;
    final extent = _grid ? _rowHeight + _tileGap : _rowHeight;
    if (above + (row + 1.5) * extent <= height) return 0;
    return above + math.max(0, row - 1.5) * extent;
  }

  @override
  void didUpdateWidget(EpisodesPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing != oldWidget.playing) {
      _range = _ranges.indexOf(_playing + 1);
      _revealPlaying();
    } else {
      _range = _range.clamp(0, math.max(0, _ranges.rangeCount - 1));
    }
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  /// Once the new list is there.
  void _revealPlaying() =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final scroll = _scroll;
        if (!mounted || scroll == null || !scroll.hasClients) return;
        final position = scroll.position;
        scroll.jumpTo(
          _offsetOfPlaying(position.viewportDimension)
              .clamp(0, position.maxScrollExtent),
        );
      });

  void _toggleGrid() {
    setState(() => _grid = !_grid);
    unawaited(GStorage.putSetting(SettingsKeys.episodeGrid, _grid));
    _revealPlaying();
  }

  @override
  Widget build(BuildContext context) => PanePage.scrolling(
        title: widget.title.trim().isEmpty ? 'Episodes' : widget.title.trim(),
        actions: [
          if (widget.videos.isNotEmpty)
            PaneButton(
              icon: _grid ? SF.list : SF.grid,
              label: _grid ? 'Show as a list' : 'Show as a grid',
              onPressed: _toggleGrid,
            ),
          PaneButton(
            icon: SF.plus,
            label: 'Add videos',
            onPressed: widget.onAdd,
          ),
        ],
        body: LayoutBuilder(
          builder: (context, constraints) => _list(constraints.maxHeight),
        ),
      );

  Widget _list(double height) => CustomScrollView(
        shrinkWrap: true,
        controller: _scroll ??=
            ScrollController(initialScrollOffset: _offsetOfPlaying(height)),
        slivers: [
          SliverToBoxAdapter(
            child: SizedBox(
              height: _headingHeight,
              child: PaneHeading(switch (widget.videos.length) {
                0 => 'No videos',
                1 => '1 video',
                final count => '$count videos',
              }),
            ),
          ),
          if (_ranges.hasRanges)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: EpisodeRangeStrip(
                  height: _rangesHeight - 10,
                  ranges: _ranges,
                  labelOf: (range) =>
                      '${widget.videos[range.start - 1].number}–'
                      '${widget.videos[range.end - 1].number}',
                  selectedIndex: _range,
                  activeRangeIndex:
                      _playing < 0 ? null : _ranges.indexOf(_playing + 1),
                  onSelected: (range) {
                    setState(() => _range = range);
                    _revealPlaying();
                  },
                ),
              ),
            ),
          if (widget.videos.isNotEmpty)
            SliverPadding(
              padding: PaneSection.margin +
                  EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              sliver: _grid ? _tiles() : _rows(),
            ),
        ],
      );

  ShowVideo _videoAt(int index) => widget.videos[_shown.start - 1 + index];

  Widget _rows() {
    final count = _shownCount;
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(PaneSection.radius),
      ),
      sliver: SliverFixedExtentList.builder(
        itemExtent: _rowHeight,
        itemCount: count,
        itemBuilder: (context, index) {
          final video = _videoAt(index);
          final playing = video.number == widget.playing;
          Radius corner(bool rounded) =>
              Radius.circular(rounded ? PaneSection.radius : 0);
          return Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.vertical(
              top: corner(index == 0),
              bottom: corner(index == count - 1),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: PaneRow(
                    title: episodeLine(
                        video.number, widget.nameOf(video.number)),
                    note: playing
                        ? 'Playing'
                        : video.episode.status == DownloadStatus.downloading
                            ? '${downloadPercent(video.episode)}%'
                            : null,
                    trailing: _mark(video, size: 18),
                    selected: playing,
                    onPressed: () => widget.onSelected(video.number),
                  ),
                ),
                if (index > 0)
                  const Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: PaneDivider(),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _tiles() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _columns,
        mainAxisSpacing: _tileGap,
        crossAxisSpacing: _tileGap,
        mainAxisExtent: _rowHeight,
      ),
      itemCount: _shownCount,
      itemBuilder: (context, index) {
        final video = _videoAt(index);
        final playing = video.number == widget.playing;
        void select() => widget.onSelected(video.number);
        return Semantics(
          button: true,
          selected: playing,
          label: episodeTitle(video.number, widget.nameOf(video.number)),
          excludeSemantics: true,
          onTap: select,
          child: Material(
            color: playing ? colors.onSurface : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: select,
              child: Stack(
                children: [
                  Center(
                    child: Text(
                      '${video.number}',
                      maxLines: 1,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: playing ? colors.surface : colors.onSurface,
                      ),
                    ),
                  ),
                  if (_mark(video, size: 11) case final mark? when !playing)
                    Positioned(top: 5, right: 6, child: mark),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Only for what isn't simply a file on this phone.
  Widget? _mark(ShowVideo video, {required double size}) {
    if (video.episode.status == DownloadStatus.completed) return null;
    final (icon, color) = downloadStatusIcon(
        video.episode.status, Theme.of(context).colorScheme);
    return Semantics(
      label: downloadStatusLabel(video.episode),
      child: SFIcon(icon, size: size, color: color),
    );
  }
}
