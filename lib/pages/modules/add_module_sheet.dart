import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/pane.dart';
import 'package:kazumi/bean/widget/search_field.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/services/video_link.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:path/path.dart' as path;

/// Asks for a module, or a list of them, and adds it.
Future<void> showAddModule(BuildContext context, ModulesController modules) =>
    showPaneSheet(context, AddModulePage(modules: modules));

/// Shows what is in a list of modules that was added before.
Future<void> showRepository(
  BuildContext context,
  ModulesController modules,
  AddedRepository repository,
) =>
    showPaneSheet(
        context, _RepositoryPage(modules: modules, repository: repository));

/// What people should know before they add one.
final _whatItIs = 'A module is a small program. It can ask any site on the '
    'internet, but doesn\'t get to anything else on $thisDevice. The sites learn '
    'which shows you open.';

/// The first page: where the module is.
class AddModulePage extends StatefulWidget {
  const AddModulePage({super.key, required this.modules, this.link});

  final ModulesController modules;

  /// Opened at once, for someone who has entered it somewhere else.
  final Uri? link;

  @override
  State<AddModulePage> createState() => _AddModulePageState();
}

class _AddModulePageState extends State<AddModulePage> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (widget.link case final link?) {
      _text.text = '$link';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openLink());
      });
    }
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

  Future<void> _openLink() async {
    final text = ModuleAddress.within(_text.text);
    final address = VideoLink.read(text);
    if (address == null) {
      setState(() => _problem = 'Enter an address that starts with https://');
      return;
    }
    _focus.unfocus();
    await _open(
        () => widget.modules.open(address, isGuess: !text.contains('://')));
  }

  /// A module is one file or two, so that both can be chosen together.
  Future<void> _openFiles() => _open(() async {
        final chosen = await FilePicker.platform
            .pickFiles(type: FileType.any, allowMultiple: true);
        final files = [
          for (final file in chosen?.files ?? const <PlatformFile>[])
            if (file.path case final path?) File(path),
        ];
        if (files.isEmpty) return null;
        try {
          final found = <String, List<int>>{};
          for (final file in files) {
            // Something else was chosen. It could be a whole video.
            if (await file.length() > 5 * 1024 * 1024) {
              throw const ModuleFailure('This file isn\'t a module');
            }
            found[path.basename(file.path)] = await file.readAsBytes();
          }
          return await widget.modules.read(found);
        } finally {
          unawaited(VideoFiles.forget(files));
        }
      });

  Future<void> _open(Future<FoundFile?> Function() read) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      final found = await read();
      if (!mounted) return;
      switch (found) {
        case null:
          break;
        case final FoundModule found:
          PaneNavigator.of(context)
              .push(_PreviewPage(modules: widget.modules, found: found));
        case FoundRepository(:final repository):
          await widget.modules.addRepository(repository);
          if (!mounted) return;
          PaneNavigator.of(context)
              .push(_RepositoryPage(modules: widget.modules, open: repository));
      }
    } on ModuleFailure catch (failure) {
      problem = failure.message;
    } catch (e, stackTrace) {
      KazumiLogger().e('AddModulePage: failed to read a module',
          error: e, stackTrace: stackTrace);
      problem = 'Couldn\'t read it. Try again';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) => PanePage(
        title: 'Add a module',
        children: [
          PaneSection(
            children: [
              _LinkField(
                controller: _text,
                focusNode: _focus,
                readOnly: _busy,
                onPaste: _paste,
                onSubmitted: _openLink,
              ),
              PaneRow(
                icon: SF.file,
                title: isDesktop ? 'Choose files' : 'Choose from Files',
                onPressed: () => unawaited(_openFiles()),
              ),
            ],
          ),
          if (_problem case final problem?)
            PaneNote(problem, isProblem: true)
          else
            const PaneNote('The link of a module made for Sora, or of a list of '
                'them. Starumi comes without any, so only add what you trust.'),
          PaneAction(
            label: 'Continue',
            busy: _busy,
            onPressed: _text.text.trim().isEmpty ? null : _openLink,
          ),
          const _KeyboardSpace(),
        ],
      );
}

class _LinkField extends StatelessWidget {
  const _LinkField({
    required this.controller,
    required this.focusNode,
    required this.readOnly,
    required this.onPaste,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool readOnly;
  final VoidCallback onPaste;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            focusNode: focusNode,
            readOnly: readOnly,
            keyboardType: TextInputType.url,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => onSubmitted(),
            style: style,
            decoration: InputDecoration(
              hintText: 'https://…',
              hintStyle: style?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.fromLTRB(18, 13, 0, 13),
              isDense: true,
            ),
          ),
        ),
        controller.text.isEmpty
            ? SearchFieldButton(
                icon: SF.paste,
                label: 'Paste',
                onPressed: onPaste,
              )
            : SearchFieldButton(
                icon: SF.clear,
                label: 'Clear text',
                onPressed: controller.clear,
              ),
      ],
    );
  }
}

/// Keeps the end of a page above the keyboard.
class _KeyboardSpace extends StatelessWidget {
  const _KeyboardSpace();

  @override
  Widget build(BuildContext context) => SizedBox(
        height: math.max(
          0,
          MediaQuery.viewInsetsOf(context).bottom -
              MediaQuery.paddingOf(context).bottom,
        ),
      );
}

/// Says what a module is before it is added.
class _PreviewPage extends StatefulWidget {
  const _PreviewPage({required this.modules, required this.found});

  final ModulesController modules;
  final FoundModule found;

  @override
  State<_PreviewPage> createState() => _PreviewPageState();
}

class _PreviewPageState extends State<_PreviewPage> {
  bool _busy = false;

  ModuleDefinition get _module => widget.found.module;

  Future<void> _add() async {
    setState(() => _busy = true);
    await widget.modules.add(widget.found);
    if (!mounted) return;
    KazumiDialog.showToast(message: 'Added ${_module.name}');
    PaneNavigator.of(context).close();
  }

  @override
  Widget build(BuildContext context) => PanePage(
        title: _module.name,
        children: [
          PaneSection(
            children: [
              for (final (title, value) in [
                ('Plays from', _module.site?.host ?? ''),
                ('Language', _module.language),
                ('Quality', _module.quality),
                ('Made by', _module.author),
                ('Version', _module.version),
              ])
                if (value.isNotEmpty) _FactRow(title, value),
            ],
          ),
          PaneNote(_whatItIs),
          PaneAction(
            label: widget.modules.moduleWith(_module.id) == null
                ? 'Add module'
                : 'Replace module',
            busy: _busy,
            onPressed: _add,
          ),
        ],
      );
}

/// A name in grey and what it is, over several lines if need be.
class _FactRow extends StatelessWidget {
  const _FactRow(this.title, this.value);

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.bodyLarge
                  ?.copyWith(color: colors.onSurface),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The modules of a list, each to be looked at and added.
class _RepositoryPage extends StatefulWidget {
  const _RepositoryPage({required this.modules, this.open, this.repository})
      : assert(open != null || repository != null);

  final ModulesController modules;

  /// Null when it has to be read first.
  final ModuleRepository? open;
  final AddedRepository? repository;

  @override
  State<_RepositoryPage> createState() => _RepositoryPageState();
}

class _RepositoryPageState extends State<_RepositoryPage> {
  late ModuleRepository? _list = widget.open;
  String? _problem;

  /// The one that is being read.
  RepositoryEntry? _opening;
  bool _isAddingAll = false;

  @override
  void initState() {
    super.initState();
    if (_list == null) unawaited(_read());
  }

  Future<void> _read() async {
    setState(() => _problem = null);
    try {
      final found = await widget.modules.open(widget.repository!.address);
      if (!mounted) return;
      setState(() => switch (found) {
            FoundRepository(:final repository) => _list = repository,
            FoundModule() =>
              _problem = 'There is no list at its address any more',
          });
    } on ModuleFailure catch (failure) {
      if (mounted) setState(() => _problem = failure.message);
    }
  }

  Future<void> _openEntry(RepositoryEntry entry) async {
    if (_opening != null || _isAddingAll) return;
    setState(() {
      _opening = entry;
      _problem = null;
    });
    String? problem;
    try {
      final found = await widget.modules.openEntry(entry);
      if (!mounted) return;
      PaneNavigator.of(context)
          .push(_PreviewPage(modules: widget.modules, found: found));
    } on ModuleFailure catch (failure) {
      problem = failure.message;
    }
    if (!mounted) return;
    setState(() {
      _opening = null;
      _problem = problem;
    });
  }

  Future<void> _addAll(ModuleRepository list) async {
    if (_opening != null || _isAddingAll) return;
    setState(() {
      _isAddingAll = true;
      _problem = null;
    });
    final problems = await widget.modules.addAll(list);
    if (!mounted) return;
    setState(() {
      _isAddingAll = false;
      _problem = switch (problems.entries.toList()) {
        [] => null,
        [MapEntry(:final key, :final value)] =>
          'Couldn\'t add ${key.name}. $value',
        final all => 'Couldn\'t add '
            '${all.map((problem) => problem.key.name).join(', ')}. '
            'Tap one to see why',
      };
    });
  }

  Future<void> _remove() async {
    final address = _list?.address ?? widget.repository!.address;
    for (final repository in widget.modules.repositories.toList()) {
      if (repository.address == address) {
        await widget.modules.removeRepository(repository);
      }
    }
    if (mounted) PaneNavigator.of(context).close();
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    final left = [
      for (final entry in list?.modules ?? const <RepositoryEntry>[])
        if (widget.modules.moduleWith(entry.id) == null) entry,
    ];
    return PanePage(
      title: list?.name ?? widget.repository!.name,
      children: [
        if (list != null && list.modules.isNotEmpty)
          PaneSection(
            children: [
              for (final entry in list.modules)
                PaneRow(
                  title: entry.name,
                  detail: entry.description.isEmpty ? null : entry.description,
                  note: left.contains(entry) ? null : 'Added',
                  trailing: _opening == entry
                      ? const CupertinoActivityIndicator()
                      : null,
                  leadsOn: _opening != entry,
                  onPressed: () => unawaited(_openEntry(entry)),
                ),
            ],
          ),
        if (_problem case final problem?)
          PaneNote(problem, isProblem: true)
        else if (list == null)
          const Padding(
            padding: EdgeInsets.fromLTRB(0, 10, 0, 28),
            child: CupertinoActivityIndicator(),
          )
        else if (list.modules.isEmpty)
          const PaneNote('This list is empty.')
        else if (list.author.isNotEmpty)
          PaneNote('Kept by ${list.author}.'),
        // For a single one there is its row.
        if (list != null && (left.length > 1 || _isAddingAll)) ...[
          PaneAction(
            label: 'Add all',
            busy: _isAddingAll,
            onPressed: _opening == null ? () => _addAll(list) : null,
          ),
          PaneNote(_whatItIs),
        ],
        PaneSection(
          children: [
            PaneRow(
              icon: SF.trash,
              title: 'Remove this list',
              onPressed: () => unawaited(_remove()),
            ),
          ],
        ),
      ],
    );
  }
}
