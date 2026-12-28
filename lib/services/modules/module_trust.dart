// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:crypto/crypto.dart';

import 'module_error.dart';

/// A server that people let the app talk to, though it can't do that safely.
/// It goes for this one server only, and is kept with what was entered for it.
class ModuleTrust {
  /// Without encryption.
  const ModuleTrust.plain(this.server) : certificate = null;

  /// With a certificate that nobody vouches for, known by its SHA-256.
  const ModuleTrust.certificate(this.server, String this.certificate);

  /// Null when nothing was decided for the server that [values] speak of.
  static ModuleTrust? of(Map<String, String> values) =>
      switch (values[_key]?.split(' ')) {
        [final server] => ModuleTrust.plain(server),
        [final server, final certificate] =>
          ModuleTrust.certificate(server, certificate),
        _ => null,
      };

  /// No field of a module can take its place, see [reserves].
  static const _key = '*trust';

  static bool reserves(String key) => key.startsWith('*');

  static String nameOf(String host, int port) => '$host:$port';
  static String printOf(X509Certificate certificate) =>
      '${sha256.convert(certificate.der)}';

  /// Its name and port.
  final String server;
  final String? certificate;

  bool get isPlain => certificate == null;

  /// What is kept of it.
  Map<String, String> get entry => {
        _key: [server, ?certificate].join(' '),
      };

  bool goesFor(Uri address) =>
      address.isScheme(isPlain ? 'http' : 'https') &&
      server == nameOf(address.host, address.port);

  bool allows(Uri address) => isPlain && goesFor(address);

  bool accepts(X509Certificate certificate, String host, int port) =>
      !isPlain &&
      server == nameOf(host, port) &&
      this.certificate == printOf(certificate);
}

/// The server can't be talked to safely. Whoever owns it may go on all the same
/// with [trust].
class ModuleDoubt extends ModuleException {
  const ModuleDoubt(super.message, this.host, this.trust)
      : super(code: 'doubt');

  final String host;
  final ModuleTrust trust;
}
