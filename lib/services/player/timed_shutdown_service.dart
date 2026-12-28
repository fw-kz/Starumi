import 'dart:async';
import 'package:flutter/cupertino.dart'
    show
        CupertinoTheme,
        CupertinoThemeData,
        CupertinoTimerPicker,
        CupertinoTimerPickerMode;
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/logging/logger.dart';

class TimedShutdownService {
  static final TimedShutdownService _instance =
      TimedShutdownService._internal();
  factory TimedShutdownService() => _instance;
  TimedShutdownService._internal();

  Timer? _shutdownTimer;
  int _remainingSeconds = 0;
  KazumiDialogHandle<void>? _expiryDialog;
  int _lastSetMinutes = 0;
  VoidCallback? _onExpiredCallback;

  final ValueNotifier<int> remainingSecondsNotifier = ValueNotifier<int>(0);

  final ValueNotifier<int> setMinutesNotifier = ValueNotifier<int>(0);

  bool get isActive => _shutdownTimer != null && _shutdownTimer!.isActive;
  int get setMinutes => setMinutesNotifier.value;

  void start(int minutes, {VoidCallback? onExpired}) {
    cancel();
    if (minutes <= 0) return;

    _lastSetMinutes = minutes;
    _remainingSeconds = minutes * 60;
    remainingSecondsNotifier.value = _remainingSeconds;
    setMinutesNotifier.value = minutes;
    _onExpiredCallback = onExpired;
    _shutdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_remainingSeconds > 0) {
        _remainingSeconds--;
        remainingSecondsNotifier.value = _remainingSeconds;
      }

      if (_remainingSeconds <= 0) {
        timer.cancel();
        _shutdownTimer = null;
        _onTimerExpired();
      }
    });
  }

  void cancel() {
    _shutdownTimer?.cancel();
    _shutdownTimer = null;
    _remainingSeconds = 0;
    _onExpiredCallback = null;
    if (remainingSecondsNotifier.value != 0) {
      remainingSecondsNotifier.value = 0;
    }
    if (setMinutesNotifier.value != 0) {
      setMinutesNotifier.value = 0;
    }
    _expiryDialog?.dismiss();
    _expiryDialog = null;
  }

  void _onTimerExpired() {
    setMinutesNotifier.value = 0;
    try {
      _onExpiredCallback?.call();
    } catch (e) {
      KazumiLogger()
          .e('TimedShutdownService: onExpired callback failed', error: e);
    }

    _showTimerExpiredDialog();
  }

  void _showTimerExpiredDialog() {
    if (_expiryDialog?.isActive ?? false) return;
    final dialog = _expiryDialog = KazumiDialogHandle<void>();

    KazumiDialog.show<void>(
      handle: dialog,
      clickMaskDismiss: false,
      onDismiss: () {
        if (identical(_expiryDialog, dialog)) _expiryDialog = null;
      },
      builder: (context) {
        return AppAlert(
          title: 'Sleep timer',
          message: 'Time is up, so the video is paused.',
          actions: [
            AlertAction('Close', onPressed: dialog.dismiss),
            AlertAction(
              'Repeat',
              isPreferred: true,
              onPressed: () {
                start(_lastSetMinutes, onExpired: _onExpiredCallback);
                KazumiDialog.showToast(message: 'Timer restarted for $_lastSetMinutes minutes');
              },
            ),
          ],
        );
      },
    );
  }

  String formatRemainingTime() {
    int totalSeconds = remainingSecondsNotifier.value;
    if (totalSeconds <= 0) return '00:00';
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String formatMinutesToDisplay(int totalMinutes) {
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours > 0 && minutes > 0) {
      return '$hours h $minutes min';
    } else if (hours > 0) {
      return '$hours h';
    } else {
      return '$minutes minutes';
    }
  }

  static void showCustomTimerDialog({
    VoidCallback? onExpired,
  }) {
    KazumiDialog.show(
      builder: (context) => _CustomTimerDialog(
        onExpired: onExpired,
      ),
    );
  }
}

class _CustomTimerDialog extends StatefulWidget {
  const _CustomTimerDialog({
    required this.onExpired,
  });

  final VoidCallback? onExpired;

  @override
  State<_CustomTimerDialog> createState() => _CustomTimerDialogState();
}

class _CustomTimerDialogState extends State<_CustomTimerDialog> {
  int _minutes = 30;

  void _confirm() {
    KazumiDialog.dismiss(context: context);
    TimedShutdownService().start(_minutes, onExpired: widget.onExpired);
    KazumiDialog.showToast(
      message:
          'Stopping in ${TimedShutdownService().formatMinutesToDisplay(_minutes)}',
    );
  }

  @override
  Widget build(BuildContext context) => AppAlert(
        title: 'Sleep timer',
        message: 'The video pauses when the time is up.',
        content: SizedBox(
          height: 180,
          child: CupertinoTheme(
            data: CupertinoThemeData(
                brightness: Theme.of(context).brightness),
            child: CupertinoTimerPicker(
              mode: CupertinoTimerPickerMode.hm,
              initialTimerDuration: Duration(minutes: _minutes),
              onTimerDurationChanged: (time) =>
                  setState(() => _minutes = time.inMinutes),
            ),
          ),
        ),
        actions: [
          AlertAction('Cancel',
              onPressed: () => KazumiDialog.dismiss(context: context)),
          AlertAction(
            'Start',
            isPreferred: true,
            onPressed: _minutes > 0 ? _confirm : null,
          ),
        ],
      );
}
