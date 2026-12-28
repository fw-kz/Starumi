// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';

/// Keeps the secrets of the modules in the Keychain of the iPhone, one entry
/// for each module, and nowhere else.
class ModuleCredentialsStore {
  ModuleCredentialsStore();

  static const _keychain = MethodChannel('starumi/keychain');

  /// What the Keychain didn't take, which can come from how the app was signed.
  /// It is good until the app is closed.
  final _notKept = <String, Map<String, String>>{};

  static String _key(String moduleId) => 'starumi.module.secret/$moduleId';

  /// Whether the secrets of a module are still there the next time the app
  /// opens.
  bool keepsSecretsOf(String moduleId) => !_notKept.containsKey(moduleId);

  Future<Map<String, String>> _read(String moduleId) async {
    if (_notKept[moduleId] case final secrets?) return secrets;
    try {
      final text = await _keychain
          .invokeMethod<String>('read', {'account': _key(moduleId)});
      if (text == null) return const {};
      return {
        for (final MapEntry(:key, :value) in (jsonDecode(text) as Map).entries)
          '$key': '$value',
      };
    } catch (e) {
      KazumiLogger()
          .w('ModuleCredentialsStore: failed to read secrets', error: e);
      return const {};
    }
  }

  Future<void> writeSecret({
    required String moduleId,
    required String fieldKey,
    required String value,
  }) async {
    final secrets = {...await _read(moduleId), fieldKey: value};
    try {
      await _keychain.invokeMethod<void>('write', {
        'account': _key(moduleId),
        'value': jsonEncode(secrets),
      });
      _notKept.remove(moduleId);
    } catch (e) {
      KazumiLogger()
          .e('ModuleCredentialsStore: failed to save a secret', error: e);
      _notKept[moduleId] = secrets;
    }
  }

  Future<String?> readSecret({
    required String moduleId,
    required String fieldKey,
  }) async =>
      (await _read(moduleId))[fieldKey];

  Future<void> deleteAllForModule(String moduleId) async {
    _notKept.remove(moduleId);
    await _forget('delete', {'account': _key(moduleId)});
  }

  /// The Keychain keeps things after an app is deleted. When the app is
  /// installed again, nothing in there belongs to a module any more.
  Future<void> deleteAll() => _forget('deleteAll');

  Future<void> _forget(String method, [Object? arguments]) async {
    try {
      await _keychain.invokeMethod<void>(method, arguments);
    } catch (e) {
      KazumiLogger()
          .w('ModuleCredentialsStore: failed to delete secrets', error: e);
    }
  }
}
