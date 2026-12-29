import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/utils/platform.dart';

/// "5. The Journey's End" where there is one line for an episode, or
/// "Episode 5" when nobody has named it.
String episodeLine(int number, String name) =>
    name.isEmpty ? 'Episode $number' : '$number. $name';

/// "Episode 5 · The Journey's End" where it stands by itself.
String episodeTitle(int number, String name) =>
    name.isEmpty ? 'Episode $number' : 'Episode $number · $name';

/// [name] without the ones that only repeat the number, as the sources of
/// before 0.8.1 wrote them.
String properEpisodeName(int number, String name) {
  final trimmed = name.trim();
  final onlyNumber = RegExp(
    '^(?:第|episode|ep\\.?|e|#)?\\s*0*$number\\s*[话話集回]?\$',
    caseSensitive: false,
  );
  return onlyNumber.hasMatch(trimmed) ? '' : trimmed;
}

int downloadPercent(DownloadEpisode episode) =>
    (episode.progressPercent.clamp(0, 1) * 100).round();

(IconData, Color) downloadStatusIcon(int status, ColorScheme colors) =>
    switch (status) {
      DownloadStatus.completed => (SF.checkFill, colors.primary),
      DownloadStatus.linked => (SF.link, colors.onSurfaceVariant),
      DownloadStatus.failed => (SF.alert, colors.error),
      DownloadStatus.paused => (SF.pauseCircle, colors.onSurfaceVariant),
      _ => (SF.clock, colors.onSurfaceVariant),
    };

String downloadStatusLabel(DownloadEpisode episode) =>
    switch (episode.status) {
      DownloadStatus.completed => 'On $thisDevice',
      DownloadStatus.linked => 'Plays from a link',
      DownloadStatus.downloading => 'Downloading ${downloadPercent(episode)}%',
      DownloadStatus.failed => 'Download failed',
      DownloadStatus.paused => 'Download paused',
      _ => 'Waiting to download',
    };
