import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the list of authorities can be read, and read twice', () {
    final list = File('licenses/ech_http/cacert.pem').readAsBytesSync();
    SecurityContext(withTrustedRoots: true)
      ..setTrustedCertificatesBytes(list)
      ..setTrustedCertificatesBytes(list);
  });
}
