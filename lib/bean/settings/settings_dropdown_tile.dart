import 'package:flutter/material.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/glass_menu_button.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/symbols.dart';

/// A row whose value is chosen from a menu.
class SettingsDropdownTile<T> extends StatelessWidget with GroupedRow {
  const SettingsDropdownTile({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.leading,
    this.description,
    this.fallbackLabel = '',
    this.enabled = true,
  });

  final Widget title;
  final IconData? leading;
  final Widget? description;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final String fallbackLabel;
  final bool enabled;

  @override
  bool get hasLeading => leading != null;

  @override
  Widget build(BuildContext context) {
    final enabled = this.enabled && options.isNotEmpty;
    VoidCallback? open;
    return SettingsTile(
      leading: leading,
      title: title,
      description: description,
      enabled: enabled,
      onPressed: (_) => open?.call(),
      // The menu opens out of the value.
      value: GlassMenu(
        enabled: enabled,
        entries: [
          for (final MapEntry(key: option, value: label) in options.entries)
            GlassMenuEntry(
              label: label,
              selected: option == value,
              onPressed: () => onChanged(option),
            ),
        ],
        builder: (_, toggle) {
          open = toggle;
          return Text(options[value] ?? fallbackLabel);
        },
      ),
      trailing: const SFIcon(SF.chevronUpDown, size: 16),
    );
  }
}
