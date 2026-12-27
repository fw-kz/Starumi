import 'package:flutter_modular/flutter_modular.dart' show inject;
import 'package:kazumi/pages/modules/modules_controller.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/storage/storage.dart';

/// The current choice shown in grey at the end of a settings row.
abstract final class SettingsSummary {
  static String theme() => switch (GStorage.getSetting(SettingsKeys.themeMode)) {
        'light' => 'Light',
        'dark' => 'Dark',
        _ => 'System',
      };

  static String modules() {
    final modules = inject<ModulesController>().modules;
    final on = modules.where((module) => module.isOn).length;
    return modules.isEmpty
        ? 'None'
        : on == 0
            ? 'Off'
            : '$on on';
  }

  static String library() =>
      GStorage.getSetting(SettingsKeys.defaultCollectLayout) == 'list'
          ? 'List'
          : 'Grid';

  static String parallelDownloads() =>
      '${GStorage.getSetting(SettingsKeys.downloadParallelEpisodes)} at once';

  static String sync() {
    final on = [
      if (GStorage.getSetting(SettingsKeys.webDavEnable)) 'WebDAV',
      if (GStorage.getSetting(SettingsKeys.bangumiSyncEnable)) 'Bangumi',
    ];
    return on.isEmpty ? 'Off' : on.join(', ');
  }

  static String? proxy() =>
      GStorage.getSetting(SettingsKeys.proxyEnable) ? 'Proxy on' : null;

  static String version() => ApiEndpoints.version;
}
