import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/update_dialog.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/symbols.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/app_updater.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/storage/storage.dart';

/// How the app behaves on a computer: when it opens, what closing it does, and
/// where new versions come from.
class DesktopSettingsPage extends StatefulWidget {
  const DesktopSettingsPage({super.key});

  @override
  State<DesktopSettingsPage> createState() => _DesktopSettingsPageState();
}

class _DesktopSettingsPageState extends State<DesktopSettingsPage> {
  final _window = AppWindow.instance;
  bool _atLaunch = false;
  bool _inBackground = false;
  bool _closeToTray = GStorage.getSetting(SettingsKeys.closeToTray);
  bool _check = GStorage.getSetting(SettingsKeys.checkForUpdates);
  bool _looking = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final now = await _window.openedAtLaunch();
      if (!mounted) return;
      setState(() {
        _atLaunch = now.on;
        _inBackground = now.inBackground;
      });
    } catch (e) {
      KazumiLogger().w('DesktopSettings: no answer from Windows', error: e);
    }
  }

  Future<void> _setAtLaunch(bool on, {required bool inBackground}) async {
    setState(() {
      _atLaunch = on;
      _inBackground = inBackground;
    });
    var done = false;
    try {
      done = await _window.setOpenedAtLaunch(on, inBackground: inBackground);
    } catch (e) {
      KazumiLogger().w('DesktopSettings: couldn\'t change it', error: e);
    }
    if (!done) {
      KazumiDialog.showToast(message: 'Windows didn\'t allow the change');
      await _read();
    }
  }

  Future<void> _lookForUpdate() async {
    setState(() => _looking = true);
    try {
      final update = await AppUpdater.find();
      if (!mounted) return;
      if (update == null) {
        KazumiDialog.showToast(message: 'Starumi is up to date');
      } else {
        await showUpdate(update);
      }
    } catch (e) {
      KazumiLogger().w('DesktopSettings: couldn\'t look', error: e);
      KazumiDialog.showToast(
          message: 'Couldn\'t check for updates. Try again later');
    } finally {
      if (mounted) setState(() => _looking = false);
    }
  }

  @override
  Widget build(BuildContext context) => SettingsDetailScaffold(
        large: true,
        title: const Text('Desktop'),
        body: SettingsList(
          sections: [
            SettingsSection(
              title: const Text('Startup'),
              bottomInfo: const Text(
                  'In the background, Starumi waits as an icon beside the clock '
                  'until you open it.'),
              tiles: [
                SettingsTile.switchTile(
                  leading: SF.openOut,
                  title: const Text('Open at launch'),
                  description: const Text('Opens when Windows starts'),
                  initialValue: _atLaunch,
                  onToggle: (value) => _setAtLaunch(value ?? !_atLaunch,
                      inBackground: _inBackground),
                ),
                SettingsTile.switchTile(
                  leading: SF.moon,
                  enabled: _atLaunch,
                  title: const Text('Open in background'),
                  initialValue: _atLaunch && _inBackground,
                  onToggle: (value) => _setAtLaunch(true,
                      inBackground: value ?? !_inBackground),
                ),
              ],
            ),
            SettingsSection(
              title: const Text('Window'),
              bottomInfo: const Text(
                  'Right-click the icon beside the clock to quit. Windows may '
                  'keep it behind the small arrow there.'),
              tiles: [
                SettingsTile.switchTile(
                  leading: SF.save,
                  title: const Text('Close to tray'),
                  description:
                      const Text('Closing the window keeps Starumi running'),
                  initialValue: _closeToTray,
                  onToggle: (value) async {
                    setState(() => _closeToTray = value ?? !_closeToTray);
                    await _window.setCloseToTray(_closeToTray);
                  },
                ),
              ],
            ),
            SettingsSection(
              title: const Text('Updates'),
              tiles: [
                SettingsTile.switchTile(
                  leading: SF.sync,
                  title: const Text('Check automatically'),
                  description: const Text('Looks for a new version at the start'),
                  initialValue: _check,
                  onToggle: (value) async {
                    setState(() => _check = value ?? !_check);
                    await GStorage.putSetting(
                        SettingsKeys.checkForUpdates, _check);
                  },
                ),
                SettingsTile(
                  leading: SF.downloads,
                  title: const Text('Check for updates'),
                  value: Text(_looking ? 'Checking' : ApiEndpoints.version),
                  enabled: !_looking,
                  onPressed: (_) => _lookForUpdate(),
                ),
              ],
            ),
          ],
        ),
      );
}
