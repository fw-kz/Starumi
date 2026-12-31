import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';

/// Windows only fetches the certificate of an authority once a browser has met
/// it. Until then connections from here are refused, although the site is fine.
/// So the list of Mozilla comes with the app, beside what Windows knows.
abstract final class TrustedRoots {
  static Future<void> load() async {
    if (!Platform.isWindows && !Platform.isLinux) return;
    try {
      final list = await rootBundle.load('licenses/ech_http/cacert.pem');
      SecurityContext.defaultContext.setTrustedCertificatesBytes(
          list.buffer.asUint8List(list.offsetInBytes, list.lengthInBytes));
    } catch (e) {
      KazumiLogger().w('TrustedRoots: the list couldn\'t be read', error: e);
    }
  }
}
