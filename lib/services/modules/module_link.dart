import 'dart:convert';

import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_server.dart';

/// What a link or a file turned out to be.
sealed class FoundFile {
  const FoundFile();
}

class FoundModule extends FoundFile {
  const FoundModule(this.module, this.script);

  final ModuleDefinition module;

  /// The script itself.
  final String script;
}

class FoundRepository extends FoundFile {
  const FoundRepository(this.repository);

  final ModuleRepository repository;
}

/// Reads modules with their scripts, and lists of them, from a link or from
/// files.
class ModuleLink {
  const ModuleLink(this._server);

  final ModuleServer _server;

  Future<FoundFile> open(Uri address) async =>
      (await openIf(address, (_) => true))!;

  /// The same, but without the script of a module that isn't [isWanted]. Null
  /// for such a one.
  Future<FoundFile?> openIf(
      Uri address, bool Function(ModuleDefinition module) isWanted) async {
    final file = ModuleAddress.ofFile(address);
    final text = _textOf(await _server.fetch(file));
    try {
      final json = _jsonIn(text);
      if (ModuleRepository.isOne(json)) {
        return FoundRepository(ModuleRepository.read(json, address: file));
      }
      final module = ModuleDefinition.read(json, address: file);
      if (!isWanted(module)) return null;
      return FoundModule(module, await _scriptOf(module));
    } on ModuleFormatException catch (e) {
      throw ModuleFailure(e.message);
    }
  }

  /// Reads what was chosen from Files, by the names of the files: that of a
  /// module, and its script if that isn't somewhere else.
  Future<FoundModule> read(Map<String, List<int>> files) async {
    final scripts = [
      for (final MapEntry(:key, :value) in files.entries)
        if (key.toLowerCase().endsWith('.js')) _textOf(value),
    ];
    final others = [
      for (final MapEntry(:key, :value) in files.entries)
        if (!key.toLowerCase().endsWith('.js')) value,
    ];
    if (others.isEmpty) {
      throw const ModuleFailure('This is the script of a module. Choose its '
          '.json file together with it');
    }
    if (others.length > 1 || scripts.length > 1) {
      throw const ModuleFailure('Choose one module at a time');
    }
    try {
      final json = _jsonIn(_textOf(others.single));
      if (ModuleRepository.isOne(json)) {
        throw const ModuleFailure('This is a list of modules. Add it with its '
            'link, because the modules are beside it');
      }
      final module =
          ModuleDefinition.read(json, hasScript: scripts.isNotEmpty);
      return FoundModule(
          module, scripts.firstOrNull ?? await _scriptOf(module));
    } on ModuleFormatException catch (e) {
      throw ModuleFailure(e.message);
    }
  }

  Future<String> _scriptOf(ModuleDefinition module) async {
    final String script;
    try {
      script = _textOf(await _server.fetch(module.script!));
    } on ModuleFailure catch (failure) {
      if (!failure.isMissing) rethrow;
      throw const ModuleFailure(
          'The module is there, but its script has gone');
    }
    if (_isPage(script)) {
      throw const ModuleFailure('The module leads to a web page and not to '
          'its script');
    }
    return script;
  }

  static String _textOf(List<int> bytes) =>
      utf8.decode(bytes, allowMalformed: true).replaceFirst('\uFEFF', '').trim();

  static bool _isPage(String text) => text.startsWith('<');

  static Object? _jsonIn(String text) {
    try {
      return jsonDecode(text);
    } on FormatException {
      throw ModuleFormatException(_isPage(text)
          ? 'This is a web page and not a module. Copy the address of the '
              '.json file itself'
          : text.contains('searchResults')
              ? 'This is the script of a module. Use the address of the .json '
                  'file that leads to it'
              : 'This isn\'t a module, or there is a mistake in its file');
    }
  }
}
