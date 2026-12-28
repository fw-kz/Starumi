import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/episode_range_strip.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/services/storage/storage.dart';

/// The videos of the show over the picture, opened at the one that plays.
class EpisodesPane extends StatefulWidget {
  const EpisodesPane({
    super.key,
    required this.title,
    required this.episodes,
    required this.nameOf,
    required this.playing,
    required this.onSelected,
    required this.onAdd,
  });

  final String title;

  /// In order.
  final List<PlayableEpisode> episodes;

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
  static const _rangesHeight = 46.0;

  late int _range = _ranges.indexOf(_playing + 1);
  bool _grid = GStorage.getSetting(SettingsKeys.episodeGrid);
  ScrollController? _scroll;

  /// Where the video that plays is in the list, or -1.
  int get _playing =>
      widget.episodes.indexWhere((episode) => episode.number == widget.playing);
  EpisodeRanges get _ranges => EpisodeRanges(widget.episodes.length);

  /// Counted from 1.
  EpisodeRange get _shown => _ranges.boundsOf(_range);
  int get _shownCount => _shown.end - _shown.start + 1;

  double _scaled(double size) => MediaQuery.textScalerOf(context).scale(size);
  double get _rowHeight => math.max(PaneRow.minHeight, _scaled(22) + 12);
  double get _headingHeight => _scaled(22) + 8;
  int get _columns => EpisodeTiles.columnsFor(context);

  /// How far to scroll for the episode that plays, with the one before it in
  /// view as well. The top is best for as long as it shows both.
  double _offsetOfPlaying(double height) {
    final index = _playing + 1 - _shown.start;
    if (index <= 0 || index >= _shownCount) return 0;
    final above = _headingHeight + (_ranges.hasRanges ? _rangesHeight : 0);
    final row = _grid ? index ~/ _columns : index;
    final extent = _grid ? _rowHeight + EpisodeTiles.gap : _rowHeight;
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
          if (widget.episodes.isNotEmpty)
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
              child: PaneHeading(switch (widget.episodes.length) {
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
                      '${widget.episodes[range.start - 1].number}–'
                      '${widget.episodes[range.end - 1].number}',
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
          if (widget.episodes.isNotEmpty)
            SliverPadding(
              padding: PaneSection.margin +
                  EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
              sliver: _grid ? _tiles() : _rows(),
            ),
        ],
      );

  PlayableEpisode _episodeAt(int index) =>
      widget.episodes[_shown.start - 1 + index];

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
          final episode = _episodeAt(index);
          final video = episode.video?.episode;
          final playing = episode.number == widget.playing;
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
                        episode.number, widget.nameOf(episode.number)),
                    note: playing
                        ? 'Playing'
                        : video?.status == DownloadStatus.downloading
                            ? '${downloadPercent(video!)}%'
                            : null,
                    trailing: _markOf(context, episode, size: 18),
                    selected: playing,
                    onPressed: () => widget.onSelected(episode.number),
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

  Widget _tiles() => EpisodeTiles(
        episodes: [for (var i = 0; i < _shownCount; i++) _episodeAt(i)],
        nameOf: widget.nameOf,
        playing: widget.playing,
        onSelected: widget.onSelected,
        rowHeight: _rowHeight,
      );
}

/// The number of each episode on a tile of its own.
class EpisodeTiles extends StatelessWidget {
  const EpisodeTiles({
    super.key,
    required this.episodes,
    required this.nameOf,
    required this.playing,
    required this.onSelected,
    this.rowHeight,
  });

  final List<PlayableEpisode> episodes;
  final String Function(int episode) nameOf;
  final int playing;
  final ValueChanged<int> onSelected;
  final double? rowHeight;

  static const gap = 8.0;

  static int columnsFor(BuildContext context) => math.max(
      1, (5 / (MediaQuery.textScalerOf(context).scale(15) / 15)).round());

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columnsFor(context),
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
        mainAxisExtent: rowHeight ??
            math.max(PaneRow.minHeight,
                MediaQuery.textScalerOf(context).scale(22) + 12),
      ),
      itemCount: episodes.length,
      itemBuilder: (context, index) {
        final episode = episodes[index];
        final isPlaying = episode.number == playing;
        void select() => onSelected(episode.number);
        return Semantics(
          button: true,
          selected: isPlaying,
          label: episodeTitle(episode.number, nameOf(episode.number)),
          excludeSemantics: true,
          onTap: select,
          child: Material(
            color: isPlaying ? colors.onSurface : colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: select,
              child: Stack(
                children: [
                  Center(
                    child: Text(
                      '${episode.number}',
                      maxLines: 1,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: isPlaying ? colors.surface : colors.onSurface,
                      ),
                    ),
                  ),
                  if (_markOf(context, episode, size: 11) case final mark?
                      when !isPlaying)
                    Positioned(top: 5, right: 6, child: mark),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Only for a video of one's own that isn't simply a file on this phone.
Widget? _markOf(BuildContext context, PlayableEpisode episode,
    {required double size}) {
  final video = episode.video?.episode;
  if (video == null || video.status == DownloadStatus.completed) return null;
  final (icon, color) =
      downloadStatusIcon(video.status, Theme.of(context).colorScheme);
  return Semantics(
    label: downloadStatusLabel(video),
    child: SFIcon(icon, size: size, color: color),
  );
}
