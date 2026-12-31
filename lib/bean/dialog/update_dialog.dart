import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/app_updater.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/app_window.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:url_launcher/url_launcher.dart';

bool _hasLooked = false;

/// Looks for a new version a moment after the app has opened. One that someone
/// has put off comes up again the next day.
Future<void> offerUpdateAtStart() async {
  if (_hasLooked) return;
  _hasLooked = true;
  if (!AppUpdater.isInstalled ||
      !GStorage.getSetting(SettingsKeys.checkForUpdates)) {
    return;
  }
  await Future<void>.delayed(const Duration(seconds: 3));
  try {
    final update = await AppUpdater.find();
    if (update == null ||
        GStorage.getSetting(SettingsKeys.updatePutOff) == _putOff(update)) {
      return;
    }
    // Nobody would see it before.
    await AppWindow.instance.whenShown();
    await showUpdate(update);
  } catch (e) {
    KazumiLogger().w('AppUpdater: couldn\'t look for an update', error: e);
  }
}

String _putOff(AppUpdate update) {
  final day = DateTime.now();
  return '${update.version} ${day.year}-${day.month}-${day.day}';
}

Future<void> showUpdate(AppUpdate update) => KazumiDialog.show<void>(
      clickMaskDismiss: false,
      builder: (context) => _UpdateDialog(update),
    );

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog(this.update);

  final AppUpdate update;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  /// How much of it is here, while it is on its way.
  double? _progress;
  String? _problem;
  CancelToken? _cancel;

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  void _later() {
    unawaited(GStorage.putSetting(
        SettingsKeys.updatePutOff, _putOff(widget.update)));
    Navigator.of(context).pop();
  }

  Future<void> _update() async {
    if (!AppUpdater.isInstalled) {
      Navigator.of(context).pop();
      await launchUrl(Uri.parse('${ApiEndpoints.sourceUrl}/releases/latest'),
          mode: LaunchMode.externalApplication);
      return;
    }
    final cancel = _cancel = CancelToken();
    setState(() {
      _progress = 0;
      _problem = null;
    });
    try {
      final file = await AppUpdater.download(
        widget.update,
        cancel: cancel,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
      );
      if (cancel.isCancelled) return;
      await AppUpdater.install(file);
    } catch (e) {
      if (cancel.isCancelled || !mounted) return;
      KazumiLogger().w('AppUpdater: couldn\'t update', error: e);
      setState(() {
        _progress = null;
        _problem = e is DamagedUpdate
            ? 'The download was damaged, so nothing was installed. Try again.'
            : 'Couldn\'t download the update. Check your connection and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final update = widget.update;
    final progress = _progress;
    if (progress != null) {
      return AppAlert(
        title: 'Updating to ${update.version}',
        message: progress < 1
            ? 'Starumi closes when the download is done, and opens again by itself.'
            : 'Installing. Starumi opens again in a moment.',
        content: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        actions: [
          AlertAction(
            'Cancel',
            onPressed: progress < 1 ? () => Navigator.of(context).pop() : null,
          ),
        ],
      );
    }
    return AppAlert(
      title: 'Starumi ${update.version} is out',
      message: _problem ?? 'You have ${ApiEndpoints.version}.',
      content: update.notes.isEmpty
          ? null
          : ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(update.notes, style: theme.textTheme.bodyMedium),
              ),
            ),
      actions: [
        AlertAction('Later', onPressed: _later),
        AlertAction(
          AppUpdater.isInstalled ? 'Update' : 'Download',
          isPreferred: true,
          onPressed: _update,
        ),
      ],
    );
  }
}
