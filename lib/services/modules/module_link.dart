import 'package:kazumi/services/modules/module_definition.dart';
import 'package:kazumi/services/modules/module_server.dart';
import 'package:kazumi/services/modules/second_format.dart';

/// What a link or a file turned out to be.
sealed class FoundFile {
  const FoundFile();
}

class FoundModule extends FoundFile {
  const FoundModule(this.module, {this.address});

  final ModuleDefinition module;

  /// Where newer versions will be. Null for a file.
  final Uri? address;
}

class FoundRepository extends FoundFile {
  const FoundRepository(this.repository);

  final ModuleRepository repository;
}

/// Reads modules, and lists of them, from a link or a file.
class ModuleLink {
  const ModuleLink(this._server);

  final ModuleServer _server;

  Future<FoundFile> open(Uri address) async {
    final file = fileOf(address);
    final List<int> bytes;
    try {
      bytes = await _server.fetch(file);
    } on ModuleFailure catch (failure) {
      if (!failure.isMissing) rethrow;
      throw const ModuleFailure('There is nothing at this address');
    }
    return read(bytes, address: file);
  }

  static Future<FoundFile> read(List<int> bytes, {Uri? address}) async {
    final Object? json;
    try {
      json = await ModuleServer.readJson(bytes);
    } on FormatException {
      throw ModuleFailure(address == null
          ? 'This file isn\'t a module for Starumi'
          : 'There is no module at this address');
    }
    try {
      if (!ModuleRepository.isOne(json)) {
        return FoundModule(
          ModuleDefinition.read(SecondFormat.isOne(json)
              ? SecondFormat.translate(json)
              : json),
          address: address,
        );
      }
      if (address == null) {
        throw const ModuleFailure('This is a list of modules. Add it with its '
            'link, because the modules are beside it');
      }
      return FoundRepository(ModuleRepository.read(json, address: address));
    } on ModuleFormatException catch (e) {
      throw ModuleFailure(e.message);
    }
  }

  /// On GitHub people copy the address of the page that shows a file.
  static Uri fileOf(Uri address) {
    final parts = address.pathSegments;
    if (address.host != 'github.com' ||
        parts.length < 5 ||
        !const {'blob', 'raw'}.contains(parts[2])) {
      return address;
    }
    return Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: [parts[0], parts[1], ...parts.skip(3)],
    );
  }
}
