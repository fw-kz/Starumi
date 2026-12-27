import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/modules/add_module_sheet.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_server.dart';

/// One module: whether it is used, who is signed in and whether it works.
class ModulePage extends StatefulWidget {
  const ModulePage({
    super.key,
    required this.moduleId,
    required this.controller,
  });

  final String moduleId;
  final ModulesController controller;

  @override
  State<ModulePage> createState() => _ModulePageState();
}

class _ModulePageState extends State<ModulePage> {
  ModulesController get _controller => widget.controller;

  /// What the page shows while it leaves after the module was deleted.
  AddedModule? _last;

  bool _testing = false;
  ({String text, bool isProblem})? _result;

  Future<void> _test(AddedModule module) async {
    if (_testing) return;
    setState(() {
      _testing = true;
      _result = null;
    });
    ({String text, bool isProblem}) result;
    try {
      result = (text: await _controller.test(module), isProblem: false);
    } on ModuleFailure catch (failure) {
      result = (text: failure.message, isProblem: true);
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = result;
    });
  }

  Future<void> _signIn(AddedModule module) async {
    await showModuleSignIn(context, _controller, module);
    if (mounted) setState(() => _result = null);
  }

  Future<void> _delete(AddedModule module) async {
    final sure = await KazumiDialog.show<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${module.name}?'),
        content: const Text('Starumi forgets the module and how you signed in. '
            'The videos stay where they are.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    context.maybePop();
    await _controller.remove(module);
  }

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          final module = _controller.moduleWith(widget.moduleId) ?? _last;
          if (module == null) {
            return const SettingsDetailScaffold(
              title: Text('Module'),
              large: true,
              body: SizedBox.shrink(),
            );
          }
          _last = module;
          final update = _controller.updates[module.id];
          return SettingsDetailScaffold(
            title: Text(module.name),
            large: true,
            body: SettingsList(
              sections: [
                SettingsSection(
                  tiles: [
                    SettingsTile<void>.switchTile(
                      title: const Text('Use this module'),
                      initialValue: module.isOn,
                      onToggle: (isOn) => unawaited(
                          _controller.setOn(module, isOn ?? !module.isOn)),
                    ),
                    if (update != null)
                      SettingsTile<void>(
                        title: Text('Update to ${update.module.version}'),
                        onPressed: (_) =>
                            unawaited(_controller.update(module)),
                        trailing: const SettingsChevron(),
                      ),
                  ],
                  bottomInfo: module.definition.description.isEmpty
                      ? null
                      : Text(module.definition.description),
                ),
                if (module.definition.needsSignIn) _account(module),
                if (!module.needsSignIn) _testSection(context, module),
                _about(module),
                SettingsSection(
                  tiles: [
                    SettingsTile<void>(
                      leading: SF.trash,
                      title: const Text('Delete module'),
                      onPressed: (_) => unawaited(_delete(module)),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );

  Widget _account(AddedModule module) {
    final account = module.account;
    return SettingsSection(
      title: const Text('Account'),
      tiles: [
        if (account != null)
          for (final field in module.definition.fields)
            if (!field.isSecret && (account[field.key] ?? '').isNotEmpty)
              SettingsTile<void>(
                title: Text(field.label),
                value: Text(field.type == SignInFieldType.url
                    ? account[field.key]!.replaceFirst('https://', '')
                    : account[field.key]!),
              ),
        SettingsTile<void>(
          title: Text(account == null ? 'Sign in' : 'Sign in again'),
          trailing: const SettingsChevron(),
          onPressed: (_) => unawaited(_signIn(module)),
        ),
        if (account != null)
          SettingsTile<void>(
            title: const Text('Sign out'),
            onPressed: (_) => unawaited(_controller.signOut(module)),
          ),
      ],
      bottomInfo: switch (ModuleTrust.of(account ?? const {})) {
        _ when module.isExpired =>
          const Text('The server doesn\'t know this iPhone any more.'),
        _ when account != null && !module.isKept =>
          const Text('The Keychain of this iPhone couldn\'t save this, so '
              'you have to sign in again when Starumi opens the next time.'),
        final trust? when trust.isPlain =>
          const Text('The connection to this server isn\'t encrypted.'),
        _? => const Text('You trust the certificate of this server.'),
        null => null,
      },
    );
  }

  Widget _testSection(BuildContext context, AddedModule module) =>
      SettingsSection(
        tiles: [
          SettingsTile<void>(
            title: const Text('Test it'),
            trailing: _testing
                ? const CupertinoActivityIndicator()
                : _result?.isProblem == false
                    ? SFIcon(
                        SF.check,
                        size: 20,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
            onPressed: (_) => unawaited(_test(module)),
          ),
        ],
        bottomInfo: switch (_result) {
          null => const Text('Looks for a show and asks for its video.'),
          (:final text, :final isProblem) => Semantics(
              liveRegion: true,
              child: Text(
                '$text.',
                style: isProblem
                    ? TextStyle(color: Theme.of(context).colorScheme.error)
                    : null,
              ),
            ),
        },
      );

  Widget _about(AddedModule module) => SettingsSection(
        title: const Text('About'),
        tiles: [
          SettingsTile<void>(
            title: const Text('Made by'),
            value: Text(module.definition.author),
          ),
          SettingsTile<void>(
            title: const Text('Version'),
            value: Text(module.definition.version),
          ),
          SettingsTile<void>(
            title: const Text('Added from'),
            value: Text(module.link?.host ?? 'A file'),
          ),
        ],
      );
}
