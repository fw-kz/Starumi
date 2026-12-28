/// Why a module couldn't do what it was asked for, in words for the person.
class ModuleFailure implements Exception {
  const ModuleFailure(this.message, {this.isMissing = false});

  final String message;

  /// Whether the module works, but doesn't have what was asked for.
  final bool isMissing;

  @override
  String toString() => message;
}
