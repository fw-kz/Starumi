// SPDX-License-Identifier: GPL-3.0-or-later

class ModuleException implements Exception {
  const ModuleException(this.message, {this.code});

  final String message;
  final String? code;

  /// Whether signing in again is what helps.
  bool get needsSignIn => code == 'auth_required' || code == 'auth_rejected';

  /// Whether the server answered, but doesn't have it.
  bool get isMissing =>
      const {'http_404', 'http_410', 'no_video'}.contains(code);

  @override
  String toString() => message;
}

class ModuleErrors {
  static const invalidUrl = ModuleException(
    'Enter a valid web address.',
    code: 'invalid_url',
  );

  static const insecureRemoteUrl = ModuleException(
    'Use https:// for addresses outside your home network.',
    code: 'insecure_url',
  );

  static const timedOut = ModuleException(
    'The server took too long to reply.',
    code: 'timeout',
  );

  static const networkFailure = ModuleException(
    'Could not reach the server. Check the address and connection.',
    code: 'network',
  );

  /// iOS asks once whether an app may use the local network, and says nothing
  /// from then on.
  static const homeNetworkFailure = ModuleException(
    'Could not reach the server. Check the address, and that Starumi may use '
    'your local network in the Settings of your iPhone.',
    code: 'network',
  );

  static const invalidJson = ModuleException(
    'The file or reply is not valid JSON.',
    code: 'invalid_json',
  );

  static const tooLong = ModuleException(
    'The file or reply is too long.',
    code: 'too_long',
  );

  static const unsupportedFormat = ModuleException(
    'This module uses an unsupported format version.',
    code: 'unsupported_format',
  );

  static const notAModule = ModuleException(
    'This isn\'t a module for Starumi. Modules for other apps don\'t work '
    'here.',
    code: 'not_a_module',
  );

  static const unreadableModule = ModuleException(
    'This isn\'t a module, or its JSON has a mistake in it.',
    code: 'invalid_json',
  );

  /// Says which, so that whoever wrote the module can add it.
  static ModuleException missingField(String name) => ModuleException(
        'The module is missing “$name”.',
        code: 'missing_fields',
      );

  static const authRequired = ModuleException(
    'Sign in to this module first.',
    code: 'auth_required',
  );

  static const authRejected = ModuleException(
    'The server rejected the sign-in details.',
    code: 'auth_rejected',
  );

  static const noVideo = ModuleException(
    'No video address was found for this episode.',
    code: 'no_video',
  );

  static const videoMissing = ModuleException(
    'There is no video where the module says that it is.',
    code: 'no_video',
  );

  static const leaksSignIn = ModuleException(
    'The module wants to send your sign-in details to another server.',
    code: 'leaks_sign_in',
  );

  static const endlessRedirects = ModuleException(
    'The server sends the app round in circles.',
    code: 'redirects',
  );

  static ModuleException httpStatus(int statusCode) {
    if (statusCode == 401 || statusCode == 403) {
      return authRejected;
    }
    return ModuleException(
      'The server returned an error (HTTP $statusCode).',
      code: 'http_$statusCode',
    );
  }
}
