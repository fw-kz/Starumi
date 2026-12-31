import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/widget/number_stepper.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/search_field.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/modules/add_module_sheet.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/pages/modules/play_from_sheet.dart';
import 'package:kazumi/pages/video/episode_labels.dart';
import 'package:kazumi/pages/videos/videos_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/show_details_service.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/services/video_link.dart';
import 'package:kazumi/utils/episode_number.dart';
import 'package:kazumi/utils/platform.dart';

/// Asks for videos of [show] and adds them, a single one as [episode] when that
/// is given, or lets them play from a module. Returns the episodes that have a
/// new video.
Future<List<int>> showAddVideos(
  BuildContext context, {
  required BangumiItem show,
  required VideosController videos,
  required ModulesController modules,
  int? episode,
  String? problem,
}) async {
  final added = <int>[];
  await showPaneSheet(
    context,
    AddVideosPage(
      show: show,
      videos: videos,
      modules: modules,
      episode: episode,
      problem: problem,
      onAdded: added.add,
    ),
  );
  return added..sort();
}

/// The first page: where the videos are.
class AddVideosPage extends StatefulWidget {
  const AddVideosPage({
    super.key,
    required this.show,
    required this.videos,
    required this.modules,
    required this.onAdded,
    this.episode,
    this.problem,
  });

  final BangumiItem show;
  final VideosController videos;
  final ModulesController modules;
  final int? episode;

  /// Why there is nothing to play from a module.
  final String? problem;

  /// Called for each episode once its video is there.
  final ValueChanged<int> onAdded;

  @override
  State<AddVideosPage> createState() => _AddVideosPageState();
}

enum _Place { files, photos }

class _AddVideosPageState extends State<AddVideosPage> {
  late final _names = ShowDetailsService.names(widget.show.id);
  late final int? _total = widget.show.episodeCount;

  /// What a single video is for.
  late final int? _episode = widget.episode ?? (_total == 1 ? 1 : null);

  final _inFolder = ValueNotifier<List<File>>(const []);
  late final Timer _folderTimer;

  /// Copies the phone has made of what was chosen.
  final _copies = <File>[];
  Future<bool>? _adding;

  /// Where the phone is still fetching videos from.
  _Place? _busy;
  late String? _problem = widget.problem;

  @override
  void initState() {
    super.initState();
    _lookIntoFolder();
    _folderTimer = Timer.periodic(
        const Duration(seconds: 2), (_) => unawaited(_lookIntoFolder()));
  }

  @override
  void dispose() {
    _folderTimer.cancel();
    _inFolder.dispose();
    // Those that weren't added would only take up room.
    unawaited((_adding ?? Future.value(false))
        .whenComplete(() => VideoFiles.forget(_copies)));
    super.dispose();
  }

  Future<void> _lookIntoFolder() async {
    final files = await VideoFiles.inFolder();
    if (mounted && !setEquals({..._paths(files)}, {..._paths(_inFolder.value)})) {
      _inFolder.value = files;
    }
  }

  static Iterable<String> _paths(List<File> files) =>
      files.map((file) => file.path);

  Future<void> _chooseFrom(_Place place) async {
    if (_busy != null) return;
    setState(() {
      _busy = place;
      _problem = null;
    });
    try {
      final files = await switch (place) {
        _Place.files => VideoFiles.fromFiles(),
        _Place.photos => VideoFiles.fromPhotos(),
      };
      _copies.addAll(files);
      if (!mounted) return unawaited(VideoFiles.forget(files));
      if (files.isEmpty) return;
      _goOnWith(
        switch (place) {
          _Place.files => VideoFiles.pair(files),
          _Place.photos => [for (final file in files) ChosenVideo(file)],
        },
        subtitlesOnly: files.every((file) => VideoFiles.isSubtitles(file.path)),
      );
    } catch (e, stackTrace) {
      KazumiLogger().e('AddVideosPage: failed to choose videos',
          error: e, stackTrace: stackTrace);
      if (mounted) {
        setState(() => _problem = 'Couldn\'t get the video. Try again');
      }
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  /// Adds [chosen] at once when there is no doubt about the episode.
  void _goOnWith(List<ChosenVideo> chosen, {bool subtitlesOnly = false}) {
    if (chosen.isEmpty) {
      setState(() => _problem = subtitlesOnly
          ? 'Choose the video together with its subtitles'
          : 'Starumi can\'t play this kind of file');
      return;
    }
    if (_episode case final episode? when chosen.length == 1) {
      unawaited(_add({episode: chosen.single}));
      return;
    }
    final first = _episode ?? 1;
    PaneNavigator.of(context).push(_EpisodesPage(
      chosen: chosen,
      episodes: episodeNumbersFor(
        [for (final video in chosen) video.name],
        first: first,
        total: _total,
      ),
      first: first,
      names: _names,
      taken: {
        for (final video in widget.videos.videosOf(widget.show.id))
          video.number,
      },
      onAdd: _add,
    ));
  }

  Future<bool> _add(Map<int, ChosenVideo> chosen) => _adding = _run(
        () async {
          final names = await _knownNames();
          for (final episode in chosen.keys.toList()..sort()) {
            final video = chosen[episode]!;
            await widget.videos.addFile(
              widget.show,
              episode,
              video.file,
              name: names[episode] ?? '',
              subtitles: video.subtitles,
            );
            widget.onAdded(episode);
          }
        },
      );

  Future<bool> _addLink(int episode, Uri address) => _run(() async {
        final names = await _knownNames();
        await widget.videos.addLink(widget.show, episode, address,
            name: names[episode] ?? '');
        widget.onAdded(episode);
      });

  /// Without a connection the video is added all the same.
  Future<Map<int, String>> _knownNames() => _names
      .timeout(const Duration(seconds: 2), onTimeout: () => const {});

  /// Closes the sheet when [work] is done. False if it couldn't be.
  Future<bool> _run(Future<void> Function() work) async {
    try {
      await work();
      if (mounted) PaneNavigator.of(context).close();
      return true;
    } catch (e, stackTrace) {
      KazumiLogger().e('AddVideosPage: failed to add videos',
          error: e, stackTrace: stackTrace);
      if (mounted) {
        setState(() => _problem = 'Couldn\'t add the video. Try again');
        PaneNavigator.of(context).back();
      }
      return false;
    }
  }

  void _openLinkPage() {
    final taken = {
      for (final video in widget.videos.videosOf(widget.show.id)) video.number,
    };
    var next = 1;
    while (taken.contains(next)) {
      next++;
    }
    PaneNavigator.of(context).push(_LinkPage(
      episode: _episode,
      next: next,
      onAdd: _addLink,
      modules: widget.modules,
    ));
  }

  @override
  Widget build(BuildContext context) => PanePage(
        title: switch (_episode) {
          null => 'Add videos',
          _ when _total == 1 => 'Add a video',
          final episode => 'Add episode $episode',
        },
        children: [
          PaneSection(
            children: [
              if (isDesktop)
                _place(_Place.files, SF.file, 'Choose files')
              else ...[
                _place(_Place.files, SF.file, 'Choose from Files'),
                _place(_Place.photos, SF.photos, 'Choose from Photos'),
                _ComputerRow(
                  inFolder: _inFolder,
                  onPressed: () => PaneNavigator.of(context).push(_ComputerPage(
                    inFolder: _inFolder,
                    onChosen: (files) => _goOnWith(VideoFiles.pair(files)),
                  )),
                ),
              ],
              PaneRow(
                icon: SF.link,
                title: 'Use a link',
                leadsOn: true,
                onPressed: _openLinkPage,
              ),
            ],
          ),
          if (_problem case final problem?) PaneNote(problem, isProblem: true),
          if (widget.modules.canPlay)
            PaneSection(
              children: [
                PaneRow(
                  icon: SF.modules,
                  title: 'From a module',
                  note: widget.modules.sourceOf(widget.show.id)?.module.name,
                  leadsOn: true,
                  onPressed: () => PaneNavigator.of(context).push(PlayFromPage(
                    show: widget.show,
                    modules: widget.modules,
                  )),
                ),
              ],
            ),
          PaneNote(isDesktop
              ? 'Starumi plays files from where they are, so leave them there.'
              : 'Starumi keeps its own copy of a file, so you can '
                  'delete the original afterwards.'),
        ],
      );

  PaneRow _place(_Place place, IconData icon, String title) => PaneRow(
        icon: icon,
        title: title,
        trailing:
            _busy == place ? const CupertinoActivityIndicator() : null,
        onPressed: () => unawaited(_chooseFrom(place)),
      );
}

/// Asks which episodes the videos are, starting with what their names say.
class _EpisodesPage extends StatefulWidget {
  const _EpisodesPage({
    required this.chosen,
    required this.episodes,
    required this.first,
    required this.names,
    required this.taken,
    required this.onAdd,
  });

  final List<ChosenVideo> chosen;
  final List<int> episodes;

  /// Where counting them in order starts.
  final int first;
  final Future<Map<int, String>> names;

  /// The episodes that already have a video.
  final Set<int> taken;
  final Future<bool> Function(Map<int, ChosenVideo> chosen) onAdd;

  @override
  State<_EpisodesPage> createState() => _EpisodesPageState();
}

class _EpisodesPageState extends State<_EpisodesPage> {
  late var _episodes = widget.episodes;
  bool _adding = false;

  List<int> get _inOrder =>
      [for (var i = 0; i < widget.chosen.length; i++) widget.first + i];

  Future<void> _add() async {
    setState(() => _adding = true);
    final added = await widget.onAdd({
      for (final (i, video) in widget.chosen.indexed) _episodes[i]: video,
    });
    if (!added && mounted) setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.chosen.length;
    final clear = {..._episodes}.length == count;
    return PanePage.scrolling(
      title: count == 1 ? 'Which episode?' : 'Which episodes?',
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (count > 1)
                    PaneHeading(
                      '$count videos',
                      action: listEquals(_episodes, _inOrder)
                          ? null
                          : 'Count from ${widget.first}',
                      onAction: () => setState(() => _episodes = _inOrder),
                    ),
                  FutureBuilder(
                    future: widget.names,
                    builder: (context, names) => PaneSection(
                      children: [
                        for (final (i, video) in widget.chosen.indexed)
                          _VideoRow(
                            episode: _episodes[i],
                            name: names.data?[_episodes[i]] ?? '',
                            fileName: video.name ?? 'Video ${i + 1} from Photos',
                            problem: _problemOf(i),
                            onChanged: (episode) => setState(
                              () => _episodes = [..._episodes]..[i] = episode,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(
                top: 4, bottom: MediaQuery.paddingOf(context).bottom),
            child: PaneAction(
              label: count == 1 ? 'Add video' : 'Add $count videos',
              busy: _adding,
              onPressed: clear ? _add : null,
            ),
          ),
        ],
      ),
    );
  }

  ({String text, bool blocks})? _problemOf(int index) {
    final episode = _episodes[index];
    if (_episodes.where((other) => other == episode).length > 1) {
      return (text: 'Two videos can\'t be the same episode', blocks: true);
    }
    return widget.taken.contains(episode)
        ? (text: 'Replaces the video you have', blocks: false)
        : null;
  }
}

class _VideoRow extends StatelessWidget {
  const _VideoRow({
    required this.episode,
    required this.name,
    required this.fileName,
    required this.problem,
    required this.onChanged,
  });

  final int episode;
  final String name;
  final String fileName;
  final ({String text, bool blocks})? problem;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 9, 12, 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  episodeTitle(episode, name),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: small?.copyWith(color: colors.onSurfaceVariant),
                ),
                if (problem case (:final text, :final blocks))
                  Text(
                    text,
                    style: small?.copyWith(
                      color: blocks ? colors.error : colors.primary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          NumberStepper(
            label: 'Episode of $fileName',
            value: episode,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// Leads to the videos that a computer has put into the app's folder.
class _ComputerRow extends StatelessWidget implements PaneIconRow {
  const _ComputerRow({required this.inFolder, required this.onPressed});

  final ValueListenable<List<File>> inFolder;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: inFolder,
        builder: (context, files, _) {
          final count = VideoFiles.pair(files).length;
          return PaneRow(
            icon: SF.devices,
            title: 'From a computer',
            note: count == 0 ? null : '$count',
            leadsOn: true,
            onPressed: onPressed,
          );
        },
      );
}

/// Says how videos get here from a computer, and offers them once they do.
class _ComputerPage extends StatelessWidget {
  const _ComputerPage({required this.inFolder, required this.onChosen});

  final ValueListenable<List<File>> inFolder;
  final ValueChanged<List<File>> onChosen;

  @override
  Widget build(BuildContext context) => PanePage(
        title: 'From a computer',
        children: [
          const PaneSection(
            children: [
              _Step(1, 'Connect your iPhone to the computer with a cable.'),
              _Step(
                2,
                'Open Apple Devices on Windows, or Finder on a Mac, and '
                'choose your iPhone.',
              ),
              _Step(3, 'Click Files and add your videos to Starumi.'),
            ],
          ),
          ValueListenableBuilder(
            valueListenable: inFolder,
            builder: (context, files, _) {
              final count = VideoFiles.pair(files).length;
              if (count == 0) {
                return const PaneNote(
                    'They show up here as soon as they are copied.');
              }
              return PaneAction(
                label: count == 1 ? 'Add 1 video' : 'Add $count videos',
                onPressed: () => onChosen(files),
              );
            },
          ),
        ],
      );
}

class _Step extends StatelessWidget {
  const _Step(this.number, this.text);

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
              child: Text(
                '$number',
                style: style?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: Text(
                text,
                style: style?.copyWith(color: theme.colorScheme.onSurface),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Takes the address of a video.
class _LinkPage extends StatefulWidget {
  const _LinkPage({
    required this.episode,
    required this.next,
    required this.onAdd, required this.modules,
  });

  /// Null to ask for it.
  final int? episode;

  /// What it is taken for when its address doesn't say.
  final int next;
  final Future<bool> Function(int episode, Uri address) onAdd;
  final ModulesController modules;

  @override
  State<_LinkPage> createState() => _LinkPageState();
}

class _LinkPageState extends State<_LinkPage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  int? _chosenEpisode;
  bool _busy = false;
  String? _problem;

  /// Didn't answer, which doesn't have to mean that it never will.
  Uri? _unreachable;

  Uri? get _address => VideoLink.read(_text.text);

  int get _episode {
    if (widget.episode ?? _chosenEpisode case final episode?) return episode;
    final address = _address;
    return (address == null ? null : VideoLink.episodeIn(address)) ??
        widget.next;
  }

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() => _problem = null));
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (mounted && text.isNotEmpty) _text.text = text;
  }

  Future<void> _submit() async {
    final address = _address;
    if (_busy) return;
    if (address == null) {
      setState(() => _problem = 'Enter an address that starts with https://');
      return;
    }
    _focus.unfocus();
    setState(() => _busy = true);
    final found = address == _unreachable
        ? LinkCheck.fine
        : await VideoLink.check(address);
    if (!mounted) return;
    if (found == LinkCheck.fine && await widget.onAdd(_episode, address)) {
      return;
    }
    if (!mounted) return;
    if (found == LinkCheck.module) {
      // It goes where it belongs.
      setState(() => _busy = false);
      PaneNavigator.of(context)
          .push(AddModulePage(modules: widget.modules, link: address));
      return;
    }
    setState(() {
      _busy = false;
      switch (found) {
        case LinkCheck.fine || LinkCheck.module:
          break;
        case LinkCheck.notVideo:
          _problem = 'This link doesn\'t lead to a video';
        case LinkCheck.webPage:
          _problem = 'This is a web page. Use the address of the video itself';
        case LinkCheck.unreachable:
          _unreachable = address;
          _problem = 'This address doesn\'t answer at the moment';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keyboard = math.max(
      0.0,
      MediaQuery.viewInsetsOf(context).bottom -
          MediaQuery.paddingOf(context).bottom,
    );
    final address = _address;
    return PanePage(
      title: 'Use a link',
      children: [
        PaneSection(
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    focusNode: _focus,
                    // No keyboard comes up over the page there.
                    autofocus: isDesktop,
                    readOnly: _busy,
                    keyboardType: TextInputType.url,
                    textInputAction: TextInputAction.done,
                    autocorrect: false,
                    enableSuggestions: false,
                    onSubmitted: (_) => _submit(),
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: InputDecoration(
                      hintText: 'https://…',
                      hintStyle: Theme.of(context)
                          .textTheme
                          .bodyLarge
                          ?.copyWith(color: colors.onSurfaceVariant),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.fromLTRB(18, 13, 0, 13),
                      isDense: true,
                    ),
                  ),
                ),
                _text.text.isEmpty
                    ? SearchFieldButton(
                        icon: SF.paste,
                        label: 'Paste',
                        onPressed: _paste,
                      )
                    : SearchFieldButton(
                        icon: SF.clear,
                        label: 'Clear text',
                        onPressed: _text.clear,
                      ),
              ],
            ),
            if (widget.episode == null)
              _VideoEpisode(
                episode: _episode,
                onChanged: (episode) =>
                    setState(() => _chosenEpisode = episode),
              ),
          ],
        ),
        if (_problem case final problem?)
          PaneNote(problem, isProblem: true)
        else
          const PaneNote('The address of the video itself, such as one on your '
              'own computer or server. A page to watch it on won\'t do.'),
        PaneAction(
          label: address != null && address == _unreachable
              ? 'Add anyway'
              : 'Add video',
          busy: _busy,
          onPressed: _text.text.trim().isEmpty ? null : _submit,
        ),
        SizedBox(height: keyboard),
      ],
    );
  }
}

/// "Episode 5" with a stepper.
class _VideoEpisode extends StatelessWidget {
  const _VideoEpisode({required this.episode, required this.onChanged});

  final int episode;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 7, 12, 7),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Episode $episode',
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
            const SizedBox(width: 12),
            NumberStepper(
              label: 'Episode',
              value: episode,
              onChanged: onChanged,
            ),
          ],
        ),
      );
}
