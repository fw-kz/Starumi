import 'dart:async';

import 'package:dlna_dart/dlna.dart';
import 'package:flutter/material.dart';
import 'package:kazumi/bean/dialog/app_alert.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/bean/widget/symbols.dart';

class RemotePlay {
  Future<void> castVideo(String video, {required String title}) async {
    final searcher = DLNAManager();
    final dlna = await searcher.start();
    StreamSubscription<Map<String, DLNADevice>>? subscription;
    final loggedDevices = <String>{};
    var devices = <DLNADevice>[];
    void Function(void Function())? redraw;
    // The device stream is single-subscription.
    subscription = dlna.devices.stream.listen((found) {
      devices = [
        for (final MapEntry(:key, :value) in found.entries)
          if (_canPlay(key, value, loggedDevices)) value,
      ];
      redraw?.call(() {});
    });
    await KazumiDialog.show(
      builder: (context) => StatefulBuilder(builder: (context, setState) {
        redraw = setState;
        return AppAlert(
          title: 'Cast to a TV',
          message: devices.isEmpty
              ? 'Looking for TVs on your Wi-Fi…'
              : 'Choose where to play it.',
          content: devices.isEmpty
              ? const Center(child: LoadingIndicator())
              : SplitListGroup(
                  children: [
                    for (final device in devices)
                      ListTile(
                        leading: const SFIcon(SF.cast),
                        title: Text(device.info.friendlyName),
                        onTap: () => _cast(device, video, title),
                      ),
                  ],
                ),
          actions: [
            AlertAction('Close', onPressed: () => KazumiDialog.dismiss()),
          ],
        );
      }),
      onDismiss: () {
        redraw = null;
        subscription?.cancel();
        searcher.stop();
      },
    );
  }

  bool _canPlay(String key, DLNADevice device, Set<String> logged) {
    final castable = _supportsAVTransport(device);
    if (logged.add(key)) {
      KazumiLogger().i(
          'RemotePlay: found ${device.info.friendlyName} ${device.info.deviceType}${castable ? '' : ', skipped without AVTransport'}');
    }
    return castable;
  }

  Future<void> _cast(DLNADevice device, String video, String title) async {
    try {
      KazumiDialog.showToast(message: 'Casting to ${device.info.friendlyName}');
      await device.setUrl(video, title: title);
      await device.play();
    } catch (e) {
      KazumiLogger().e('RemotePlay: failed to cast to device', error: e);
      KazumiDialog.showToast(
          message: 'Couldn\'t cast to it. Try again or choose another one');
    }
  }

  // DLNADevice.controlURL resolves every cast request through this service.
  bool _supportsAVTransport(DLNADevice device) {
    return device.info.serviceList
        .any((service) => '${service['serviceId']}'.contains('AVTransport'));
  }
}
