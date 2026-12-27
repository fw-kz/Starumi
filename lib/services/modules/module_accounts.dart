import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/module_server.dart';

/// Keeps what people sign in to a module with in the Keychain of the iPhone,
/// and nowhere else.
class ModuleAccounts {
  const ModuleAccounts();

  static const _channel = MethodChannel('starumi/keychain');

  /// Null when nobody is signed in.
  Future<Map<String, String>?> read(String moduleId) async {
    try {
      final text =
          await _channel.invokeMethod<String>('read', {'account': moduleId});
      if (text == null) return null;
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(text) as Map).entries)
          '$key': '$value',
      };
    } catch (e) {
      KazumiLogger().w('ModuleAccounts: failed to read an account', error: e);
      return null;
    }
  }

  Future<void> write(String moduleId, Map<String, String> account) async {
    try {
      await _channel.invokeMethod<void>('write', {
        'account': moduleId,
        'value': jsonEncode(account),
      });
    } catch (e) {
      KazumiLogger().e('ModuleAccounts: failed to save an account', error: e);
      throw const ModuleFailure('Your iPhone\'s Keychain couldn\'t save this, '
          'and Starumi doesn\'t keep it anywhere else. Try again');
    }
  }

  Future<void> delete(String moduleId) =>
      _forget('delete', {'account': moduleId});

  /// The Keychain keeps things after an app is deleted. When the app is
  /// installed again, nothing in there belongs to a module any more.
  Future<void> deleteAll() => _forget('deleteAll');

  Future<void> _forget(String method, [Object? arguments]) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } catch (e) {
      KazumiLogger().w('ModuleAccounts: failed to delete', error: e);
    }
  }
}
