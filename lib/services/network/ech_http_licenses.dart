import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/utils/platform.dart';

void registerEchHttpLicenses() {
  LicenseRegistry.addLicense(() async* {
    const notices = {
      'libcurl': 'CURL_LICENSE',
      'BoringSSL': 'BORINGSSL_LICENSE',
      'Mozilla CA certificate data': 'CA_BUNDLE_LICENSE',
      'LLVM libc++': 'LIBCXX_LICENSE',
      'ech_http native dependencies': 'THIRD_PARTY_NOTICES.md',
    };
    for (final entry in notices.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString('licenses/ech_http/${entry.value}'));
    }
    // What the version for Windows has instead of what is on an iPhone.
    if (!isDesktop) return;
    for (final (name, file) in const [
      ('Inter', 'licenses/inter/OFL.txt'),
      ('QuickJS-ng', 'licenses/quickjs/LICENSE'),
    ]) {
      yield LicenseEntryWithLineBreaks(
          [name], await rootBundle.loadString(file));
    }
  });
}
