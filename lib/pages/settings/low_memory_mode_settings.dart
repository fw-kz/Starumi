import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/settings/settings_dropdown_tile.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/services/player/low_memory_mode.dart';
import 'package:kazumi/bean/widget/symbols.dart';

class LowMemoryModeSettingsTile extends StatefulWidget with GroupedRow {
  const LowMemoryModeSettingsTile({super.key});

  @override
  bool get hasLeading => true;

  @override
  State<LowMemoryModeSettingsTile> createState() =>
      _LowMemoryModeSettingsTileState();
}

class _LowMemoryModeSettingsTileState extends State<LowMemoryModeSettingsTile> {
  Future<void> _choose(LowMemoryMode mode) async {
    try {
      await mode.save();
    } catch (_) {
      KazumiDialog.showToast(message: 'Couldn\'t save. Try again');
    }
  }

  @override
  Widget build(BuildContext context) => _ModeBuilder(
        builder: (context, mode, _) => SettingsDropdownTile<LowMemoryMode>(
          leading: SF.dataSaver,
          title: const Text('Low memory mode'),
          value: mode,
          options: {
            for (final option in LowMemoryMode.values) option: option.label,
          },
          onChanged: _choose,
        ),
      );
}

class _ModeBuilder extends StatefulWidget {
  const _ModeBuilder({required this.builder});

  final Widget Function(BuildContext, LowMemoryMode, bool) builder;

  @override
  State<_ModeBuilder> createState() => _ModeBuilderState();
}

extension _ModePresentation on LowMemoryMode {
  String get label => switch (this) {
        LowMemoryMode.auto => 'Automatic',
        LowMemoryMode.always => 'Always on',
        LowMemoryMode.never => 'Always off',
      };
}

class _ModeBuilderState extends State<_ModeBuilder> {
  late final Stream<void> _settingsChanges = LowMemoryMode.watch();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: _settingsChanges,
      builder: (context, _) => ValueListenableBuilder<bool>(
        valueListenable: MeteredNetworkService.listenable,
        builder: (context, isMetered, _) =>
            widget.builder(context, LowMemoryMode.current, isMetered),
      ),
    );
  }
}
