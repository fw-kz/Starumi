import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/utils/format.dart';

/// The shows that have videos, and how much room these take up.
class VideosPage extends StatelessWidget {
  const VideosPage({super.key, required this.controller});

  final VideosController controller;

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const Text('My videos'),
        large: true,
        body: Observer(
          builder: (context) {
            final shows = controller.shows;
            if (shows.isEmpty) {
              return const EmptySettingsList(
                child: GeneralEmptyState(
                  icon: SF.videos,
                  title: 'No videos yet',
                  message: 'Open a show and press Play to add your own video.',
                ),
              );
            }
            final bytes = {
              for (final show in shows) show.id: _bytesOf(show.id),
            };
            final total = bytes.values.fold(0, (sum, size) => sum + size);
            return SettingsList(
              sections: [
                SettingsSection(
                  tiles: [
                    for (final show in shows)
                      _ShowRow(
                        show: show,
                        count: controller.videosOf(show.id).length,
                        bytes: bytes[show.id]!,
                        onTap: () => context.pushNamed('/settings/videos/show',
                            arguments: show),
                      ),
                  ],
                  bottomInfo: total == 0
                      ? null
                      : Text('They take up ${formatBytes(total)} on this '
                          'iPhone.'),
                ),
              ],
            );
          },
        ),
      );

  int _bytesOf(int showId) => controller
      .videosOf(showId)
      .fold(0, (sum, video) => sum + video.episode.totalBytes);
}

class _ShowRow extends StatelessWidget with GroupedRow {
  const _ShowRow({
    required this.show,
    required this.count,
    required this.bytes,
    required this.onTap,
  });

  final BangumiItem show;
  final int count;
  final int bytes;
  final VoidCallback onTap;

  static const _cover = Size(46, 66);

  @override
  bool get hasLeading => false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          statesController: SplitListRow.statesOf(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 18, 10),
            child: Row(
              children: [
                NetworkImgLayer(
                  src: show.images['large'],
                  width: _cover.width,
                  height: _cover.height,
                  borderRadius: BorderRadius.circular(8),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        show.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge
                            ?.copyWith(color: colors.onSurface),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          count == 1 ? '1 video' : '$count videos',
                          if (bytes > 0) formatBytes(bytes),
                        ].join('  ·  '),
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const SettingsChevron(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
