import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/glass_menu_button.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/videos/play_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/utils/format.dart';
import 'package:kazumi/utils/platform.dart';

/// The videos of one show: to play, to download and to delete.
class ShowVideosPage extends StatefulWidget {
  const ShowVideosPage({
    super.key,
    required this.show,
    required this.controller,
  });

  final BangumiItem show;
  final VideosController controller;

  @override
  State<ShowVideosPage> createState() => _ShowVideosPageState();
}

class _ShowVideosPageState extends State<ShowVideosPage> {
  Map<int, String> _names = const {};

  VideosController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(ShowDetailsService.names(widget.show.id).then((names) {
      if (mounted) setState(() => _names = names);
    }));
  }

  String _titleOf(ShowVideo video) => episodeLine(
        video.number,
        _names[video.number] ??
            properEpisodeName(video.number, video.episode.episodeName),
      );

  /// Where it is, or how far its download is.
  String _stateOf(ShowVideo video) {
    final episode = video.episode;
    if (episode.status == DownloadStatus.completed) {
      return formatBytes(episode.totalBytes);
    }
    if (!_controller.isLink(video)) {
      return 'Couldn\'t be finished, because its source is gone';
    }
    final host = Uri.parse(episode.networkM3u8Url).host;
    return switch (episode.status) {
      DownloadStatus.linked => 'Plays from $host',
      DownloadStatus.downloading => [
          downloadStatusLabel(episode),
          if (_controller.speedOf(video) case final speed when speed > 0)
            '${formatBytes(speed.round())}/s',
        ].join('  ·  '),
      DownloadStatus.failed when episode.errorMessage.isNotEmpty =>
        episode.errorMessage,
      _ => downloadStatusLabel(episode),
    };
  }

  Future<bool> _confirm(String title, String message) => askFirst(
        context,
        title: title,
        message: message,
        action: 'Delete',
        isDestructive: true,
      );

  Future<void> _delete(ShowVideo video) async {
    final sure = await _confirm(
      'Delete episode ${video.number}?',
      video.episode.status != DownloadStatus.completed
          ? 'The link is removed from the app.'
          : isDesktop && !_controller.isLink(video)
              ? 'The app forgets about it. The file itself stays where it is.'
              : 'The video is deleted from $thisDevice.',
    );
    if (sure) await _run(() => _controller.delete(video));
  }

  Future<void> _deleteAll() async {
    final sure = await _confirm(
      'Delete all videos?',
      isDesktop
          ? 'The app forgets every video of ${widget.show.title}, and deletes '
              'those it has downloaded. Your own files stay where they are.'
          : 'Every video of ${widget.show.title} is deleted from this iPhone.',
    );
    if (sure) await _run(() => _controller.deleteAll(widget.show.id));
  }

  Future<void> _run(Future<void> Function() work) async {
    try {
      await work();
    } catch (_) {
      KazumiDialog.showToast(message: 'Couldn\'t delete it. Try again');
    }
  }

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: Text(widget.show.title),
        large: true,
        body: Observer(
          builder: (context) {
            final videos = _controller.videosOf(widget.show.id);
            final add = SettingsTile<void>(
              leading: SF.plus,
              title: const Text('Add videos'),
              onPressed: (context) =>
                  unawaited(addVideos(context, widget.show)),
            );
            if (videos.isEmpty) {
              return EmptySettingsList(
                child: GeneralEmptyState(
                  icon: SF.videos,
                  title: 'No videos',
                  actions: [
                    FilledButton(
                      onPressed: () => addVideos(context, widget.show),
                      child: const Text('Add videos'),
                    ),
                  ],
                ),
              );
            }
            return SettingsList(
              sections: [
                SettingsSection(
                  tiles: [for (final video in videos) _row(context, video)],
                ),
                SettingsSection(
                  tiles: [
                    add,
                    SettingsTile<void>(
                      leading: SF.trash,
                      title: const Text('Delete all'),
                      onPressed: (_) => unawaited(_deleteAll()),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

  Widget _row(BuildContext context, ShowVideo video) {
    final status = video.episode.status;
    return _VideoRow(
      title: _titleOf(video),
      state: _stateOf(video),
      onPressed: _controller.canPlay(video)
          ? () => unawaited(
              playEpisode(context, widget.show, episode: video.number))
          : null,
      menu: GlassMenu(
        entries: [
          if (_controller.isLink(video) && status != DownloadStatus.completed)
            DownloadStatus.isRunning(status)
                ? GlassMenuEntry(
                    label: 'Pause download',
                    symbol: 'pause',
                    onPressed: () => unawaited(_controller.pause(video)),
                  )
                : GlassMenuEntry(
                    label: status == DownloadStatus.linked
                        ? 'Download'
                        : 'Continue download',
                    symbol: 'arrow.down.to.line',
                    onPressed: () => unawaited(_controller.download(video)),
                  ),
          GlassMenuEntry(
            label: 'Delete',
            symbol: 'trash',
            destructive: true,
            onPressed: () => unawaited(_delete(video)),
          ),
        ],
        builder: (context, toggle) => IconButton(
          tooltip: 'More for episode ${video.number}',
          onPressed: toggle,
          icon: const SFIcon(SF.more, size: 20),
        ),
      ),
    );
  }
}

class _VideoRow extends StatelessWidget with GroupedRow {
  const _VideoRow({
    required this.title,
    required this.state,
    required this.onPressed,
    required this.menu,
  });

  final String title;
  final String state;

  /// Null when it can't be played.
  final VoidCallback? onPressed;
  final Widget menu;

  @override
  bool get hasLeading => false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: Semantics(
              button: onPressed != null,
              child: InkWell(
                onTap: onPressed,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 6, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: onPressed == null
                              ? colors.onSurfaceVariant
                              : colors.onSurface,
                        ),
                      ),
                      Text(
                        state,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        // VoiceOver finds an open menu at the element it hangs from. Without
        // one of its own, all rows would share one, and only the first menu
        // would be found.
        Semantics(container: true, child: menu),
        const SizedBox(width: 6),
      ],
    );
  }
}
