import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/search_field.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/services/show_details_service.dart';

/// "Episodes · 28", then each one with a round button to play it, or to add a
/// video first.
class SliverEpisodes extends StatefulWidget {
  const SliverEpisodes({
    super.key,
    required this.episodes,
    required this.history,
    required this.playable,
    required this.newestFirst,
    required this.inset,
    required this.onPlay,
    required this.onSort,
    required this.onAdd,
    this.menuOf,
  });

  /// Null while loading.
  final List<EpisodeInfo>? episodes;

  /// How far through the show someone is.
  final History? history;

  /// The episodes that have a video.
  final Set<int> playable;
  final bool newestFirst;
  final double inset;
  final ValueChanged<int> onPlay;
  final VoidCallback onSort;
  final VoidCallback onAdd;

  /// The button at the end of an episode, for what can be done with its video.
  final Widget? Function(int episode)? menuOf;

  @override
  State<SliverEpisodes> createState() => _SliverEpisodesState();
}

class _SliverEpisodesState extends State<SliverEpisodes> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;

  @override
  void dispose() {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final SliverEpisodes(
      episodes: all,
      :history,
      :playable,
      :newestFirst,
      :inset,
      :onPlay,
      :onSort,
      :onAdd
    ) = widget;
    final episodes = all == null || !_searching
        ? all
        : findEpisodes(all, _text.text);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 14, bottom: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text.rich(
                        TextSpan(
                          text: 'Episodes',
                          children: [
                            if (all != null && all.isNotEmpty)
                              TextSpan(
                                text: '  ·  ${all.length}',
                                style: TextStyle(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w400,
                                ),
                              ),
                          ],
                        ),
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                  ),
                  if (all != null && all.length > 1)
                    IconButton(
                      tooltip: _searching ? 'Close search' : 'Search episodes',
                      onPressed: _toggleSearch,
                      icon: SFIcon(_searching ? SF.close : SF.search,
                          size: 21, color: colors.onSurface),
                    ),
                  IconButton(
                    tooltip: 'Add videos',
                    onPressed: onAdd,
                    icon: SFIcon(SF.plus, size: 22, color: colors.onSurface),
                  ),
                  IconButton(
                    tooltip: newestFirst ? 'Oldest first' : 'Newest first',
                    onPressed: onSort,
                    icon: SFIcon(SF.sortCircle, size: 24, color: colors.onSurface),
                  ),
                ],
              ),
            ),
          ),
          if (_searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: SearchField(
                  controller: _text,
                  focusNode: _focus,
                  hint: 'Name or number',
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          if (episodes == null)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Center(
                  child: SizedBox.square(
                    dimension: 24,
                    child: LoadingIndicator(),
                  ),
                ),
              ),
            )
          else if (episodes.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  _searching && all!.isNotEmpty
                      ? 'No episode is called that'
                      : 'No episodes are out yet',
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            )
          else
            SliverList.separated(
              itemCount: episodes.length,
              separatorBuilder: (_, _) => Divider(
                height: 0.5,
                thickness: 0.5,
                color: colors.outlineVariant,
              ),
              itemBuilder: (_, index) {
                final episode = episodes[
                    newestFirst ? episodes.length - 1 - index : index];
                final row = _EpisodeRow(
                  episode: episode,
                  watched:
                      history?.progresses.containsKey(episode.number) ?? false,
                  last: history?.lastWatchEpisode == episode.number,
                  playable: playable.contains(episode.number),
                  onPlay: () => onPlay(episode.number),
                );
                final menu = widget.menuOf?.call(episode.number);
                return menu == null
                    ? row
                    : Row(children: [Expanded(child: row), menu]);
              },
            ),
        ],
      ),
    );
  }
}

/// The [episodes] with [text] in their names, or with a number that begins
/// with it.
List<EpisodeInfo> findEpisodes(List<EpisodeInfo> episodes, String text) {
  final wanted = text.trim().toLowerCase();
  if (wanted.isEmpty) return episodes;
  final number = RegExp(r'^(?:episode|ep\.?|e|#)?\s*0*(\d+)$')
      .firstMatch(wanted)
      ?.group(1);
  final words = wanted.split(RegExp(r'\s+'));
  bool isNamed(EpisodeInfo episode) {
    final title = episode.title?.toLowerCase().replaceAll('’', "'") ?? '';
    return words.every((word) => title.contains(word.replaceAll('’', "'")));
  }

  return [
    for (final episode in episodes)
      if (number != null && '${episode.number}'.startsWith(number) ||
          isNamed(episode))
        episode,
  ];
}

class _EpisodeRow extends StatelessWidget {
  const _EpisodeRow({
    required this.episode,
    required this.watched,
    required this.last,
    required this.playable,
    required this.onPlay,
  });

  final EpisodeInfo episode;
  final bool watched;
  final bool last;
  final bool playable;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final seen = watched && !last;
    final small =
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final note = [
      if (episode.title != null) 'Episode ${episode.number}',
      if (last) 'Last watched' else if (seen) 'Watched',
    ].join('  ·  ');
    return Semantics(
      button: true,
      label: [
        episode.label,
        if (note.isNotEmpty) note,
        playable ? 'Play' : 'Add a video',
      ].join('. '),
      excludeSemantics: true,
      onTap: onPlay,
      child: InkWell(
        onTap: onPlay,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      episode.label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: seen
                            ? colors.onSurfaceVariant
                            : colors.onSurface,
                      ),
                    ),
                    if (note.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(note, style: small),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 14),
              if (seen) ...[
                SFIcon(SF.check, size: 15, color: colors.onSurfaceVariant),
                const SizedBox(width: 10),
              ],
              SFIcon(
                playable ? SF.playCircleFill : SF.plusCircle,
                size: 29,
                color: switch ((playable, seen)) {
                  (false, _) =>
                    colors.onSurfaceVariant.withValues(alpha: 0.7),
                  (true, true) => colors.primary.withValues(alpha: 0.55),
                  (true, false) => colors.primary,
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
