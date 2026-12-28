import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kazumi/services/modules/module_failure.dart';

typedef PhoneAnswer = ({
  int status,
  Map<String, String> headers,
  List<Cookie> cookies,
  Uint8List body,
  InternetAddress? from,
});

/// Asks sites with the network of iOS, as the apps do that modules are made
/// for. A site can tell it from others, and many only answer what they know.
class PhoneWeb {
  const PhoneWeb();

  static const _channel = MethodChannel('starumi/web');

  /// Asks once, without going where the site leads.
  Future<PhoneAnswer> ask(
    Uri address, {
    required String method,
    required Map<String, String> headers,
    required Uint8List? body,
    required bool reads,
    required int most,
    required Duration timeout,
  }) async {
    final Map<Object?, Object?> said;
    try {
      said = (await _channel.invokeMethod<Map<Object?, Object?>>('ask', {
        'address': '$address',
        'method': method,
        'headers': headers,
        'body': body,
        'reads': reads,
        'most': most,
        'timeout': timeout.inMilliseconds / 1000,
      }))!;
    } on PlatformException catch (e) {
      throw switch (e.code) {
        'timeout' => TimeoutException(null),
        'certificate' => const TlsException(),
        'lost' => const HttpException(''),
        'long' => const ModuleFailure('The answer is too long'),
        _ => const SocketException(''),
      };
    }
    return (
      status: said['status']! as int,
      headers: (said['headers']! as Map).cast<String, String>(),
      cookies: [
        for (final cookie in said['cookies']! as List) ?_cookie('$cookie'),
      ],
      body: said['body']! as Uint8List,
      from: switch (said['remote']) {
        final String address => InternetAddress.tryParse(address),
        _ => null,
      },
    );
  }

  static Cookie? _cookie(String words) {
    try {
      return Cookie.fromSetCookieValue(words);
    } on Exception {
      // One that breaks the rules isn't kept.
      return null;
    }
  }
}
