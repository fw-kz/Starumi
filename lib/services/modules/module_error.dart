// SPDX-License-Identifier: GPL-3.0-or-later

class ModuleException implements Exception {
  const ModuleException(this.message, {this.code});

  final String message;
  final String? code;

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

  static const invalidJson = ModuleException(
    'The file or reply is not valid JSON.',
    code: 'invalid_json',
  );

  static const unsupportedFormat = ModuleException(
    'This module uses an unsupported format version.',
    code: 'unsupported_format',
  );

  static const missingFields = ModuleException(
    'The module is missing required fields.',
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
