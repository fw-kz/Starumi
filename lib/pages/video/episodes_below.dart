import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/widget/press_dim.dart';
import 'package:kazumi/bean/widget/search_field.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/info/episode_section.dart' show findEpisodes;
import 'package:kazumi/pages/player/pane/episodes_pane.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/video/episode_range_strip.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/theme.dart';

/// What is below the player on a phone held upright: what plays, what comes
/// next, and the other episodes with a picture of each.
class EpisodesBelow extends StatefulWidget {
  const EpisodesBelow({
    super.key,
    required this.title,
    required this.episodes,
    required this.details,
    required this.nameOf,
    required this.watchedOf,
    required this.playing,
    required this.onSelected,
    required this.onAdd,
  });

  final String title;

  /// In order.
  final List<PlayableEpisode> episodes;

  /// What is known about each, by its number.
  final Map<int, EpisodeInfo> details;

  /// The name of an episode, empty without one.
  final String Function(int episode) nameOf;

  /// How far an episode was watched.
  final Duration Function(int episode) watchedOf;
  final int playing;
  final ValueChanged<int> onSelected;
  final VoidCallback onAdd;

  @override
  State<EpisodesBelow> createState() => _EpisodesBelowState();
}

class _EpisodesBelowState extends State<EpisodesBelow> {
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;
  bool _showsAll = false;
  bool _grid = GStorage.getSetting(SettingsKeys.episodeGrid);
  late int _range = _ranges.indexOf(_placeOfPlaying + 1);

  EpisodeRanges get _ranges => EpisodeRanges(widget.episodes.length);
  int get _placeOfPlaying => math.max(
      0,
      widget.episodes
          .indexWhere((episode) => episode.number == widget.playing));

  @override
  void didUpdateWidget(EpisodesBelow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing != oldWidget.playing) {
      _showsAll = false;
      _range = _ranges.indexOf(_placeOfPlaying + 1);
      // Back to what plays now.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients || _scroll.offset == 0) return;
        if (MediaQuery.disableAnimationsOf(context)) {
          _scroll.jumpTo(0);
        } else {
          unawaited(_scroll.animateTo(0,
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutCubic));
        }
      });
    } else {
      _range = _range.clamp(0, math.max(0, _ranges.rangeCount - 1));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _searching = !_searching;
      _text.clear();
    });
    if (_searching) _focus.requestFocus();
  }

  void _toggleGrid() {
    setState(() => _grid = !_grid);
    unawaited(GStorage.putSetting(SettingsKeys.episodeGrid, _grid));
  }

  List<PlayableEpisode> get _shown {
    if (_searching && _text.text.trim().isNotEmpty) {
      final found = {
        for (final info in findEpisodes([
          for (final episode in widget.episodes)
            EpisodeInfo(
                number: episode.number, title: widget.nameOf(episode.number)),
        ], _text.text))
          info.number,
      };
      return [
        for (final episode in widget.episodes)
          if (found.contains(episode.number)) episode,
      ];
    }
    final (:start, :end) = _ranges.boundsOf(_range);
    return widget.episodes.sublist(start - 1, end);
  }

  void _select(int episode) {
    _focus.unfocus();
    widget.onSelected(episode);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final isWhole = !_searching || _text.text.trim().isEmpty;
    final side = MediaQuery.paddingOf(context);
    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: _now(context)),
        SliverToBoxAdapter(child: _heading(context)),
        if (_searching)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDesign.pageInset, 2, AppDesign.pageInset, 8),
              child: SearchField(
                controller: _text,
                focusNode: _focus,
                hint: 'Name or number',
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
        if (_ranges.hasRanges && isWhole)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDesign.pageInset, 0, AppDesign.pageInset, 8),
              child: EpisodeRangeStrip(
                height: 36,
                ranges: _ranges,
                labelOf: (range) =>
                    '${widget.episodes[range.start - 1].number}–'
                    '${widget.episodes[range.end - 1].number}',
                selectedIndex: _range,
                activeRangeIndex: _ranges.indexOf(_placeOfPlaying + 1),
                onSelected: (range) => setState(() => _range = range),
              ),
            ),
          ),
        if (shown.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppDesign.pageInset, 12, AppDesign.pageInset, 24),
              child: Text(
                widget.episodes.isEmpty
                    ? 'Tap the plus to add a video'
                    : 'No episode is called that',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          )
        else if (_grid)
          SliverPadding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppDesign.pageInset, vertical: 4),
            sliver: EpisodeTiles(
              episodes: shown,
              nameOf: widget.nameOf,
              playing: widget.playing,
              onSelected: _select,
            ),
          )
        else
          SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, index) {
              final episode = shown[index];
              return _Episode(
                episode: episode,
                info: widget.details[episode.number],
                name: widget.nameOf(episode.number),
                watched: widget.watchedOf(episode.number),
                isPlaying: episode.number == widget.playing,
                onPressed: () => _select(episode.number),
              );
            },
          ),
        SliverToBoxAdapter(child: SizedBox(height: 24 + side.bottom)),
      ],
    );
  }

  /// What plays: its number, its name, what it is about, and the one after it.
  Widget _now(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grey =
        theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant);
    final number = widget.playing;
    final name = widget.nameOf(number);
    final info = widget.details[number];
    final about = info?.overview ?? '';
    final next = widget.episodes
        .where((episode) => episode.number > number)
        .firstOrNull
        ?.number;
    final line = [
      if (name.isNotEmpty) 'Episode $number',
      if (info?.length case final length?) '${length.inMinutes} min',
      if (info?.airDate case final date?) _date(context, date),
    ].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppDesign.pageInset, 18, AppDesign.pageInset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 3),
          Semantics(
            header: true,
            child: Text(
              name.isEmpty ? 'Episode $number' : name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineSmall,
            ),
          ),
          if (line.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(line, style: grey),
          ],
          if (about.isNotEmpty) ...[
            const SizedBox(height: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showsAll = !_showsAll),
              child: AnimatedSize(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topLeft,
                child: Text(
                  about,
                  maxLines: _showsAll ? null : 2,
                  overflow: _showsAll ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurface.withValues(alpha: 0.82)),
                ),
              ),
            ),
          ],
          if (next != null) ...[
            const SizedBox(height: 14),
            PressDim(
              label: 'Play next: ${episodeTitle(next, widget.nameOf(next))}',
              onPressed: () => _select(next),
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: ShapeDecoration(
                  color: colors.onSurface.withValues(alpha: 0.1),
                  shape: const StadiumBorder(),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    SFIcon(SF.next, size: 17, color: colors.onSurface),
                    Text('Next', style: theme.textTheme.titleSmall),
                    Expanded(
                      child: Text(
                        episodeLine(next, widget.nameOf(next)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: grey,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static String _date(BuildContext context, DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final local = date.toLocal();
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  Widget _heading(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = widget.episodes.length;
    Widget button(IconData icon, String label, VoidCallback onPressed,
            [double size = 21]) =>
        IconButton(
          tooltip: label,
          onPressed: onPressed,
          icon: SFIcon(icon, size: size, color: colors.onSurface),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppDesign.pageInset, 16, AppDesign.pageInset - 12, 2),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text.rich(
                TextSpan(
                  text: 'Episodes',
                  children: [
                    if (count > 0)
                      TextSpan(
                        text: '  ·  $count',
                        style: TextStyle(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
            ),
          ),
          if (count > 1) ...[
            button(
              _searching ? SF.close : SF.search,
              _searching ? 'Close search' : 'Search episodes',
              _toggleSearch,
            ),
            button(
              _grid ? SF.list : SF.grid,
              _grid ? 'Show as a list' : 'Show as a grid',
              _toggleGrid,
            ),
          ],
          button(SF.plus, 'Add videos', widget.onAdd, 22),
        ],
      ),
    );
  }
}

class _Episode extends StatelessWidget {
  const _Episode({
    required this.episode,
    required this.info,
    required this.name,
    required this.watched,
    required this.isPlaying,
    required this.onPressed,
  });

  final PlayableEpisode episode;
  final EpisodeInfo? info;
  final String name;
  final Duration watched;
  final bool isPlaying;
  final VoidCallback onPressed;

  static const _picture = Size(128, 72);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final length = info?.length;
    final part = length == null || length <= Duration.zero
        ? 0.0
        : (watched.inSeconds / length.inSeconds).clamp(0.0, 1.0);
    // The credits don't count.
    final isSeen = part > 0.9;
    final video = episode.video?.episode;
    final note = [
      if (name.isNotEmpty) 'Episode ${episode.number}',
      if (length != null) '${length.inMinutes} min',
      if (isSeen && !isPlaying) 'Watched',
      if (video != null && video.status != DownloadStatus.completed)
        downloadStatusLabel(video),
    ].join('  ·  ');
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isPlaying,
        child: InkWell(
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppDesign.pageInset, vertical: 7),
            child: Row(
              spacing: 14,
              children: [
                ExcludeSemantics(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox.fromSize(
                      size: _picture,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _still(context),
                          if (isPlaying)
                            ColoredBox(
                              // Lighter where there is no picture under it.
                              color: info?.picture == null
                                  ? const Color(0xFF48484A)
                                  : const Color(0x80000000),
                              child: const Center(child: _Bars()),
                            ),
                          if (part > 0 && !isSeen)
                            Align(
                              alignment: Alignment.bottomLeft,
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: _Progress(part),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        name.isEmpty ? 'Episode ${episode.number}' : name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: isPlaying
                              ? colors.primary
                              : isSeen
                                  ? colors.onSurfaceVariant
                                  : colors.onSurface,
                        ),
                      ),
                      if (isPlaying || note.isNotEmpty)
                        Text(
                          isPlaying
                              ? ['Playing', if (note.isNotEmpty) note]
                                  .join('  ·  ')
                              : note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A picture of the episode, or its number until there is one.
  Widget _still(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final number = ColoredBox(
      color: colors.onSurface.withValues(alpha: 0.09),
      child: Center(
        child: isPlaying
            ? null
            : Text(
                '${episode.number}',
                style: Theme.of(context)
                    .textTheme
                    .headlineSmall
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
      ),
    );
    final picture = info?.picture;
    if (picture == null) return number;
    return NetworkImgLayer(
      src: picture,
      width: _picture.width,
      height: _picture.height,
      borderRadius: BorderRadius.zero,
      placeholder: number,
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.part);

  final double part;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0x80FFFFFF)),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: part,
                child: const ColoredBox(color: Colors.white),
              ),
            ],
          ),
        ),
      );
}

/// The sign for what plays now. It stands still, so that nothing is drawn anew
/// beside the video.
class _Bars extends StatelessWidget {
  const _Bars();

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 3,
        children: [
          for (final height in const [11.0, 20.0, 15.0, 8.0])
            Container(
              width: 4,
              height: height,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      );
}
