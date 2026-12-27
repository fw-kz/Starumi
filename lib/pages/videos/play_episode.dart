import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/modules/add_module_sheet.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/modules/play_from_sheet.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/videos/add_videos_sheet.dart';
import 'package:kazumi/pages/videos/playable_episode.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';

/// The episode Play opens: the one a show was left at, or the next one with a
/// video if that is watched to the end or has none. Null for a show that is new.
int? episodeToPlay(History? history, Iterable<int> playable) {
  if (history == null) return playable.firstOrNull;
  final last = history.lastWatchEpisode;
  if (!isWatched(history, last) && playable.contains(last)) return last;
  return playable.where((episode) => episode > last).firstOrNull ?? last;
}

/// Whether [episode] was watched to the end. It then starts over next time.
bool isWatched(History history, int episode) =>
    history.progresses[episode]?.progress == Duration.zero;

/// The numbers of the episodes that are known to be playable, in order.
List<int> playableNumbers(int showId) => [
      for (final episode in playableEpisodes(
        showId,
        videos: inject<VideosController>(),
        modules: inject<ModulesController>(),
      ))
        episode.number,
    ];

/// Plays an episode of [show], or goes on where it was left. When nobody knows
/// of a video for it, the modules are asked, and then the person.
Future<void> playEpisode(
  BuildContext context,
  BangumiItem show, {
  int? episode,
}) async {
  final modules = inject<ModulesController>();
  final history = inject<HistoryController>().historyOf(show.id);
  int? wanted() =>
      episode ?? episodeToPlay(history, playableNumbers(show.id));
  int? ready() {
    final number = wanted();
    return playableNumbers(show.id).contains(number) ? number : null;
  }

  // There may be another one after the last that was watched to the end.
  final isOver = episode == null &&
      history != null &&
      wanted() == history.lastWatchEpisode &&
      isWatched(history, history.lastWatchEpisode);
  String? problem;
  if (ready() == null || isOver) {
    final asked = await _askModules(context, show, modules);
    if (!asked.goOn || !context.mounted) return;
    problem = asked.problem;
  }
  if (ready() == null) {
    final source = modules.sourceOf(show.id);
    final number = wanted();
    final added = await showAddVideos(
      context,
      show: show,
      videos: inject<VideosController>(),
      modules: modules,
      episode: number,
      problem: problem ??
          (source == null || number == null
              ? null
              : '${source.module.name} doesn\'t have episode $number'),
    );
    if (!context.mounted) return;
    episode ??= added.firstOrNull;
    if (ready() == null) return;
  }
  await context.pushNamed('/video/',
      arguments: VideoPlaybackArgs(show: show, episode: ready()!));
}

/// Looks for [show] in the modules, and asks if there is any doubt. What comes
/// of it is in [ModulesController.sourceOf] afterwards. Doesn't go on when
/// somebody has closed what it asked.
Future<({bool goOn, String? problem})> _askModules(
  BuildContext context,
  BangumiItem show,
  ModulesController modules,
) async {
  const stopped = (goOn: false, problem: null);
  var search = const ShowSearch();
  for (var tries = 0; tries < 2; tries++) {
    if (modules.canPlay) {
      final found = await _waitFor(context, modules, modules.search(show));
      if (found == null || !context.mounted) return stopped;
      search = found;
      if (search.source != null) return (goOn: true, problem: null);
    }
    final module = modules.signedOut;
    if (module == null) break;
    await showModuleSignIn(context, modules, module);
    if (!context.mounted || modules.signedOut != null) return stopped;
  }
  if (search.hasCandidates) {
    await showPlayFrom(context, show: show, modules: modules);
    if (!context.mounted || modules.sourceOf(show.id) == null) return stopped;
  }
  return (
    goOn: true,
    problem: switch (search.problems.firstOrNull) {
      (final module, final failure) => '${module.name}: ${failure.message}',
      null => null,
    },
  );
}

/// Most servers answer before there is anything to see. Null when somebody
/// didn't want to wait any longer.
Future<ShowSearch?> _waitFor(
  BuildContext context,
  ModulesController modules,
  Future<ShowSearch> search,
) async {
  final ready = modules.modules.where((module) => module.isReady);
  final message = ready.length == 1
      ? 'Looking in ${ready.first.name}…'
      : 'Looking in your modules…';
  ShowSearch? found = await Future.any<ShowSearch?>([
    search,
    Future.delayed(const Duration(milliseconds: 350), () => null),
  ]);
  if (found != null || !context.mounted) return found;
  final dialogs = KazumiDialogController(context: () => context);
  try {
    await dialogs.run((task) async {
      found = await task.loading(
        action: () => search,
        message: message,
        barrierDismissible: true,
      );
    });
  } finally {
    dialogs.dispose();
  }
  return found;
}

/// Adds videos to [show] and says so.
Future<List<int>> addVideos(
  BuildContext context,
  BangumiItem show, {
  int? episode,
}) async {
  final added = await showAddVideos(
    context,
    show: show,
    videos: inject<VideosController>(),
    modules: inject<ModulesController>(),
    episode: episode,
  );
  if (added.isNotEmpty) {
    KazumiDialog.showToast(
      message: added.length == 1
          ? 'Added episode ${added.single}'
          : 'Added ${added.length} videos',
    );
  }
  return added;
}
