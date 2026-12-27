import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/search_field.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_client.dart';
import 'package:kazumi/services/modules/module_server.dart';

/// Asks which show of the modules [show] is.
Future<void> showPlayFrom(
  BuildContext context, {
  required BangumiItem show,
  required ModulesController modules,
}) =>
    showPaneSheet(context, PlayFromPage(show: show, modules: modules));

/// What the modules have that could be a show, to choose from.
class PlayFromPage extends StatefulWidget {
  const PlayFromPage({super.key, required this.show, required this.modules});

  final BangumiItem show;
  final ModulesController modules;

  @override
  State<PlayFromPage> createState() => _PlayFromPageState();
}

class _PlayFromPageState extends State<PlayFromPage> {
  /// Nobody looks through more than that. A name finds the rest.
  static const _mostShown = 40;

  late final _text = TextEditingController(text: widget.show.title);
  final _focus = FocusNode();
  late final List<AddedModule> _asked = [
    for (final module in widget.modules.modules)
      if (module.isReady) module,
  ];

  /// By the id of the module. One that is still looking isn't there.
  var _answers = <String, ({List<ModuleShow> shows, String? problem})>{};
  Object _search = Object();

  /// The one whose episodes are being looked at.
  ModuleShow? _opening;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _lookFor(null);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _lookFor(String? title) {
    final search = _search = Object();
    setState(() {
      _answers = {};
      _problem = null;
    });
    for (final module in _asked) {
      unawaited(() async {
        List<ModuleShow> shows = const [];
        String? problem;
        try {
          shows = await widget.modules
              .candidates(module, widget.show, title: title);
        } on ModuleFailure catch (failure) {
          problem = failure.message;
        }
        if (!mounted || search != _search) return;
        setState(() =>
            _answers[module.id] = (shows: shows, problem: problem));
      }());
    }
  }

  void _submit(String text) {
    if (text.trim().isEmpty) return;
    _lookFor(text.trim());
  }

  Future<void> _open(AddedModule module, ModuleShow found) async {
    if (_opening != null) return;
    _focus.unfocus();
    setState(() {
      _opening = found;
      _problem = null;
    });
    String? problem;
    try {
      final seasons =
          await widget.modules.seasonsToChoose(widget.show, module, found);
      if (!mounted) return;
      if (seasons.isEmpty) {
        await _choose(() => widget.modules.choose(widget.show, module, found));
      } else {
        PaneNavigator.of(context).push(_SeasonPage(
          found: found,
          seasons: seasons,
          onChosen: (season) => _choose(() => widget.modules
              .choose(widget.show, module, found, season: season)),
        ));
      }
    } on ModuleFailure catch (failure) {
      problem = failure.message;
    }
    if (!mounted) return;
    setState(() {
      _opening = null;
      _problem = problem;
    });
  }

  Future<void> _choose(Future<ShowSearch> Function() choose) async {
    try {
      await choose();
    } catch (e, stackTrace) {
      KazumiLogger().e('PlayFromPage: failed to choose a show',
          error: e, stackTrace: stackTrace);
    }
    if (mounted) PaneNavigator.of(context).close();
  }

  @override
  Widget build(BuildContext context) => PanePage(
        title: 'Play from',
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            child: SearchField(
              controller: _text,
              focusNode: _focus,
              hint: 'Name of the show',
              busy: _answers.length < _asked.length,
              onChanged: (_) {},
              onSubmitted: _submit,
            ),
          ),
          if (_problem case final problem?) PaneNote(problem, isProblem: true),
          for (final module in _asked) ..._found(module),
          Observer(
            builder: (_) => PaneSection(
              children: [
                PaneRow(
                  title: 'None of these',
                  selected: widget.modules.isNowhere(widget.show.id),
                  onPressed: () => unawaited(_choose(
                      () => widget.modules.chooseNone(widget.show))),
                ),
              ],
            ),
          ),
        ],
      );

  List<Widget> _found(AddedModule module) {
    final answer = _answers[module.id];
    final current = widget.modules.sourceOf(widget.show.id);
    return [
      PaneHeading(module.name),
      if (answer == null)
        const Padding(
          padding: EdgeInsets.fromLTRB(0, 6, 0, 22),
          child: CupertinoActivityIndicator(),
        )
      else if (answer.problem case final problem?)
        PaneNote(problem, isProblem: true)
      else if (answer.shows.isEmpty)
        const PaneNote('Nothing by that name. Try another one.')
      else ...[
        PaneSection(
          children: [
            for (final found in answer.shows.take(_mostShown))
              PaneRow(
                title: found.title,
                note: found.year?.toString(),
                trailing: identical(_opening, found)
                    ? const CupertinoActivityIndicator()
                    : null,
                selected: current?.module.id == module.id &&
                    current?.listing.show.id == found.id,
                onPressed: () => unawaited(_open(module, found)),
              ),
          ],
        ),
        if (answer.shows.length > _mostShown)
          const PaneNote('There is more. Search for its name.'),
      ],
    ];
  }
}

/// Asks which season of what a module has it is.
class _SeasonPage extends StatefulWidget {
  const _SeasonPage({
    required this.found,
    required this.seasons,
    required this.onChosen,
  });

  final ModuleShow found;

  /// How many episodes each of them has.
  final Map<int?, int> seasons;
  final Future<void> Function(int? season) onChosen;

  @override
  State<_SeasonPage> createState() => _SeasonPageState();
}

class _SeasonPageState extends State<_SeasonPage> {
  bool _busy = false;

  Future<void> _choose(int? season) async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onChosen(season);
  }

  @override
  Widget build(BuildContext context) => PanePage(
        title: 'Which season?',
        children: [
          PaneHeading(widget.found.title),
          PaneSection(
            children: [
              for (final MapEntry(key: season, value: count)
                  in widget.seasons.entries.toList()
                    // The specials come last.
                    ..sort((a, b) => _place(a.key).compareTo(_place(b.key))))
                PaneRow(
                  title: switch (season) {
                    null => 'Without a season',
                    0 => 'Specials',
                    final season => 'Season $season',
                  },
                  note: count == 1 ? '1 episode' : '$count episodes',
                  onPressed: () => unawaited(_choose(season)),
                ),
            ],
          ),
        ],
      );

  static int _place(int? season) =>
      season == null || season == 0 ? 1 << 20 : season;
}
