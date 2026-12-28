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
import 'package:kazumi/services/modules/module_link.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/video_files.dart';
import 'package:kazumi/services/video_link.dart';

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

/// Asks for the account of a module that is already there.
Future<void> showModuleSignIn(
  BuildContext context,
  ModulesController modules,
  AddedModule module,
) =>
    showPaneSheet(
      context,
      SignInPage(
        module: module.definition,
        known: module.account ?? const {},
        onSignIn: (entered, trust) =>
            modules.signIn(module, entered, trust: trust),
      ),
    );

/// The first page: where the module is.
class AddModulePage extends StatefulWidget {
  const AddModulePage({super.key, required this.modules});

  final ModulesController modules;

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
    final text = _text.text;
    final address = VideoLink.read(text);
    if (address == null) {
      setState(() => _problem = 'Enter an address that starts with https://');
      return;
    }
    _focus.unfocus();
    await _open(
        () => widget.modules.open(address, isGuess: !text.contains('://')));
  }

  Future<void> _openFile() => _open(() async {
        final chosen = await FilePicker.platform.pickFiles(type: FileType.any);
        final path = chosen?.files.firstOrNull?.path;
        if (path == null) return null;
        final file = File(path);
        try {
          // Something else was chosen. It could be a whole video.
          if (await file.length() > 1024 * 1024) {
            throw const ModuleFailure('This file isn\'t a module for Starumi');
          }
          return await ModuleLink.read(await file.readAsBytes());
        } finally {
          unawaited(VideoFiles.forget([file]));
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
                title: 'Choose from Files',
                onPressed: () => unawaited(_openFile()),
              ),
            ],
          ),
          if (_problem case final problem?)
            PaneNote(problem, isProblem: true)
          else
            const PaneNote('The link of a module, or of a list of modules. '
                'Starumi comes without any, so only add what you trust.'),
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

  Future<void> _add([Map<String, String>? account]) async {
    await widget.modules.add(widget.found, account: account);
    if (!mounted) return;
    KazumiDialog.showToast(message: 'Added ${_module.name}');
    PaneNavigator.of(context).close();
  }

  void _goOn() {
    if (!_module.needsSignIn) {
      setState(() => _busy = true);
      unawaited(_add());
      return;
    }
    PaneNavigator.of(context).push(SignInPage(
      module: _module,
      known: widget.modules.moduleWith(_module.id)?.account ?? const {},
      onSignIn: (entered, trust) async => _add(
          await widget.modules.trySignIn(_module, entered, trust: trust)),
      closes: false,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final known = widget.modules.moduleWith(_module.id);
    return PanePage(
      title: _module.name,
      children: [
        if (_module.description.isNotEmpty) PaneNote(_module.description),
        PaneSection(
          children: [
            _FactRow('Plays from', _module.host ?? _module.server),
            if (_module.fields.isNotEmpty)
              _FactRow('Asks for',
                  _module.fields.map((field) => field.label).join(', ')),
            _FactRow('Made by', _module.author),
            _FactRow('Version', _module.version),
          ],
        ),
        PaneNote(_module.fields.isEmpty
            ? 'Its server learns which shows you open in Starumi.'
            : 'What you enter goes to that server, and your iPhone keeps it '
                'in its Keychain. The server learns which shows you open.'),
        PaneAction(
          label: _module.needsSignIn
              ? 'Continue'
              : known == null
                  ? 'Add module'
                  : 'Replace module',
          busy: _busy,
          onPressed: _goOn,
        ),
      ],
    );
  }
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

/// Asks for what a module needs to use its server, and tries it.
class SignInPage extends StatefulWidget {
  const SignInPage({
    super.key,
    required this.module,
    required this.onSignIn,
    this.known = const {},
    this.closes = true,
  });

  final ModuleDefinition module;

  /// What was entered the last time.
  final Map<String, String> known;

  /// Fails when the server doesn't accept what was entered.
  final Future<void> Function(Map<String, String> entered, ModuleTrust? trust)
      onSignIn;

  /// Whether this page closes the sheet itself.
  final bool closes;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  late final _texts = {
    for (final field in widget.module.fields)
      field.key: TextEditingController(
        text: field.isSecret
            ? ''
            : widget.known[field.key] ?? field.initial,
      ),
  };
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    for (final text in _texts.values) {
      text.addListener(() => setState(() => _problem = null));
    }
  }

  @override
  void dispose() {
    for (final text in _texts.values) {
      text.dispose();
    }
    super.dispose();
  }

  bool get _isComplete => widget.module.fields.every((field) =>
      !field.isRequired || _texts[field.key]!.text.trim().isNotEmpty);

  Future<void> _signIn([ModuleTrust? trust]) async {
    if (_busy || !_isComplete) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _busy = true);
    String problem;
    try {
      await widget.onSignIn({
        for (final MapEntry(:key, :value) in _texts.entries) key: value.text,
      }, trust);
      TextInput.finishAutofillContext();
      if (widget.closes && mounted) PaneNavigator.of(context).close();
      return;
    } on ModuleDoubt catch (doubt) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (await _isFineWith(doubt)) return _signIn(doubt.trust);
      problem = doubt.message;
    } on ModuleFailure catch (failure) {
      problem = failure.message;
    } catch (e, stackTrace) {
      KazumiLogger().e('SignInPage: failed to sign in',
          error: e, stackTrace: stackTrace);
      problem = 'Couldn\'t sign in. Try again';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<bool> _isFineWith(ModuleDoubt doubt) async {
    final (title, text, yes) = doubt.trust.isPlain
        ? (
            'Connect without encryption?',
            '${doubt.host} doesn\'t use https. Others on the way to it, such as '
                'in a public Wi-Fi, could read your password and see what you '
                'watch.',
            'Connect',
          )
        : (
            'Trust this server?',
            'Your iPhone can\'t confirm that this is ${doubt.host}, because it '
                'doesn\'t know who made the certificate. That is normal for a '
                'server that made its own. Only go on if it is yours.',
            'Trust',
          );
    final sure = await KazumiDialog.show<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return sure == true && mounted;
  }

  /// As much as the longest name needs, as far as that leaves room to type.
  double _nameWidth(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final style = Theme.of(context).textTheme.bodyLarge;
    var width = scaler.scale(92);
    for (final field in widget.module.fields) {
      final name = TextPainter(
        text: TextSpan(text: field.label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      width = math.max(width, name.width.ceilToDouble());
      name.dispose();
    }
    return math.min(width, MediaQuery.sizeOf(context).width * 0.4);
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.module.fields;
    final nameWidth = _nameWidth(context);
    final help = [
      for (final field in fields)
        if (field.help.isNotEmpty) field.help,
    ].join(' ');
    return PanePage(
      title: widget.module.signIn == null
          ? widget.module.name
          : 'Sign in to ${widget.module.name}',
      children: [
        AutofillGroup(
          child: PaneSection(
            children: [
              for (final (i, field) in fields.indexed)
                _SignInRow(
                  field: field,
                  nameWidth: nameWidth,
                  controller: _texts[field.key]!,
                  enabled: !_busy,
                  isLast: i == fields.length - 1,
                  onDone: _signIn,
                ),
            ],
          ),
        ),
        if (_problem case final problem?)
          PaneNote(problem, isProblem: true)
        else if (help.isNotEmpty)
          PaneNote(help),
        PaneAction(
          label: widget.module.signIn == null ? 'Connect' : 'Sign in',
          busy: _busy,
          onPressed: _isComplete ? _signIn : null,
        ),
        const _KeyboardSpace(),
      ],
    );
  }
}

class _SignInRow extends StatelessWidget {
  const _SignInRow({
    required this.field,
    required this.nameWidth,
    required this.controller,
    required this.enabled,
    required this.isLast,
    required this.onDone,
  });

  final SignInField field;

  /// The same for all, so that what people type stands in one column.
  final double nameWidth;
  final TextEditingController controller;
  final bool enabled;
  final bool isLast;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyLarge;
    final colors = theme.colorScheme;
    return Row(
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 18, right: 14),
          child: SizedBox(
            width: nameWidth,
            child: ExcludeSemantics(
              child: Text(
                field.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style?.copyWith(color: colors.onSurface),
              ),
            ),
          ),
        ),
        Expanded(
          child: Semantics(
            label: field.label,
            child: TextField(
              controller: controller,
              enabled: enabled,
              obscureText: field.isSecret,
              autocorrect: false,
              enableSuggestions: false,
              keyboardType: field.type == SignInFieldType.url
                  ? TextInputType.url
                  : TextInputType.text,
              textInputAction:
                  isLast ? TextInputAction.done : TextInputAction.next,
              autofillHints: switch (field.type) {
                SignInFieldType.password => const [AutofillHints.password],
                SignInFieldType.text => const [AutofillHints.username],
                _ => null,
              },
              onSubmitted: isLast ? (_) => onDone() : null,
              style: style,
              decoration: InputDecoration(
                hintText: field.isRequired ? 'Required' : 'Optional',
                hintStyle: style?.copyWith(
                    color: colors.onSurfaceVariant.withValues(alpha: 0.6)),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.fromLTRB(0, 13, 18, 13),
                isDense: true,
              ),
            ),
          ),
        ),
      ],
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
          const PaneNote('Those that need it ask you to sign in on their own '
              'page. Their servers learn which shows you open.'),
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
