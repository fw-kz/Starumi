import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/utils/platform.dart';

/// Whether [video] is only an address, and nothing of it is kept here.
bool isOnlyLink(VideosController videos, ShowVideo video) =>
    videos.isLink(video) && video.episode.status != DownloadStatus.completed;

/// Asks, and then removes [video] from the app. False if it is still there.
Future<bool> removeVideo(
  BuildContext context,
  VideosController videos,
  ShowVideo video,
) async {
  final isLink = isOnlyLink(videos, video);
  final sure = await askFirst(
    context,
    title: isLink
        ? 'Remove the link of episode ${video.number}?'
        : 'Delete episode ${video.number}?',
    message: isLink
        ? 'It is removed from the app. Where it leads stays as it is.'
        : isDesktop && !videos.isLink(video)
        ? 'The app forgets about it. The file itself stays where it is.'
        : 'The video is deleted from $thisDevice.',
    action: isLink ? 'Remove' : 'Delete',
    isDestructive: true,
  );
  if (!sure) return false;
  try {
    await videos.delete(video);
    return true;
  } catch (_) {
    KazumiDialog.showToast(message: 'Couldn\'t delete it. Try again');
    return false;
  }
}
