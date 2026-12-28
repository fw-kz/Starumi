import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/pages/modules/add_module_sheet.dart';
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/utils/theme.dart';

/// The modules people have added, in the order in which Play asks them.
class ModulesPage extends StatefulWidget {
  const ModulesPage({super.key, required this.controller});

  final ModulesController controller;

  @override
  State<ModulesPage> createState() => _ModulesPageState();
}

class _ModulesPageState extends State<ModulesPage> {
  ModulesController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.lookForUpdates());
  }

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        title: const Text('Modules'),
        large: true,
        body: Observer(
          builder: (context) {
            final modules = _controller.modules.toList();
            final repositories = _controller.repositories.toList();
            // The rows are built later, when nothing sees what they read.
            final updates = _controller.updates.keys.toSet();
            if (modules.isEmpty && repositories.isEmpty) {
              return EmptySettingsList(
                child: GeneralEmptyState(
                  icon: SF.modules,
                  title: 'No modules yet',
                  message: 'A module tells Starumi how to find shows in one '
                      'place and play them from there.',
                  actions: [
                    FilledButton(
                      onPressed: () => showAddModule(context, _controller),
                      child: const Text('Add a module'),
                    ),
                  ],
                ),
              );
            }
            return SettingsList(
              sections: [
                if (modules.isNotEmpty) _modules(context, modules, updates),
                if (repositories.isNotEmpty)
                  SettingsSection(
                    title: const Text('Lists of modules'),
                    tiles: [
                      for (final repository in repositories)
                        SettingsCategoryTile(
                          icon: SF.list,
                          title: repository.name,
                          onTap: () => showRepository(
                              context, _controller, repository),
                        ),
                    ],
                  ),
                SettingsSection(
                  tiles: [
                    SettingsTile<void>(
                      leading: SF.plus,
                      title: const Text('Add a module'),
                      onPressed: (context) =>
                          showAddModule(context, _controller),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      );

  Widget _modules(
      BuildContext context, List<AddedModule> modules, Set<String> updates) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SettingsSection(
      tiles: [
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          buildDefaultDragHandles: false,
          itemCount: modules.length,
          onReorderItem: (from, to) => unawaited(_controller.move(from, to)),
          proxyDecorator: (child, _, _) => Material(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(SplitListGroup.radius),
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
          itemBuilder: (context, index) {
            final module = modules[index];
            return ReorderableDelayedDragStartListener(
              key: ValueKey(module.id),
              index: index,
              enabled: modules.length > 1,
              child: Column(
                children: [
                  if (index > 0)
                    Divider(
                      height: 0.5,
                      thickness: 0.5,
                      indent: 62,
                      endIndent: 18,
                      color: theme.brightness == Brightness.dark
                          ? AppDesign.divider
                          : colors.outlineVariant,
                    ),
                  _ModuleRow(
                    module: module,
                    hasUpdate: updates.contains(module.id),
                    onTap: () => context.pushNamed('/settings/modules/module',
                        arguments: module.id),
                  ),
                ],
              ),
            );
          },
        ),
      ],
      bottomInfo: modules.length < 2
          ? const Text('Play uses your own videos first, and then this.')
          : const Text('Play uses your own videos first, and then asks these '
              'from top to bottom. Hold one to move it.'),
    );
  }
}

class _ModuleRow extends StatelessWidget {
  const _ModuleRow({
    required this.module,
    required this.hasUpdate,
    required this.onTap,
  });

  final AddedModule module;
  final bool hasUpdate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 38),
              child: Row(
                children: [
                  ModuleIcon(module.definition.icon),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      module.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(color: colors.onSurface),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    switch (module) {
                      AddedModule(isOn: false) => 'Off',
                      _ when hasUpdate => 'Update',
                      _ => 'On',
                    },
                    style: theme.textTheme.bodyLarge
                        ?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(width: 8),
                  const SettingsChevron(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The picture of a module, or a symbol for one without.
class ModuleIcon extends StatelessWidget {
  const ModuleIcon(this.address, {super.key, this.size = 30});

  final String address;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final symbol = SizedBox.square(
      dimension: size,
      child: SFIcon(SF.modules, size: size * 0.8, color: colors.onSurface),
    );
    if (!address.startsWith('https://')) return symbol;
    return NetworkImgLayer(
      src: address,
      width: size,
      height: size,
      borderRadius: BorderRadius.circular(size * 0.24),
      placeholder: symbol,
    );
  }
}
