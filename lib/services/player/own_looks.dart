import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/services/player/colour_look.dart';
import 'package:kazumi/services/player/look_file.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/platform.dart';

/// The looks that someone has made, or got from someone else.
class OwnLooks extends ChangeNotifier {
  OwnLooks._();

  static final instance = OwnLooks._();

  static const _phone = MethodChannel('starumi/system');

  List<OwnLook>? _all;

  List<OwnLook> get all => _all ??=
      OwnLook.decodeAll(GStorage.getSetting(SettingsKeys.ownLooks));

  Future<void> keep(List<OwnLook> looks) async {
    _all = looks;
    notifyListeners();
    await GStorage.putSetting(SettingsKeys.ownLooks, OwnLook.encodeAll(looks));
  }

  /// Adds what is in a file. One with the same name stays as well.
  Future<OwnLook> add(
      ({String name, ColourGrade grade, int strength}) found) async {
    final names = {for (final look in all) look.name.toLowerCase()};
    var name = found.name;
    for (var i = 2; names.contains(name.toLowerCase()); i++) {
      name = '${found.name} $i';
    }
    final look = OwnLook(
      id: 'own${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      grade: found.grade,
      strength: found.strength,
    );
    await keep([...all, look]);
    return look;
  }

  /// Asks for a file. Null when none was chosen, and a [FormatException] for
  /// one that isn't a look.
  Future<OwnLook?> import() async {
    final chosen = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose a look',
      // A phone only knows the kinds of file that its apps have told it about.
      type: isDesktop ? FileType.custom : FileType.any,
      allowedExtensions: isDesktop ? const [LookFile.extension] : null,
    );
    final path = chosen?.files.firstOrNull?.path;
    return path == null ? null : add(await readFile(File(path)));
  }

  static Future<({String name, ColourGrade grade, int strength})> readFile(
      File file) async {
    if (await file.length() > LookFile.mostBytes) {
      throw const FormatException('too large');
    }
    return read(utf8.decode(await file.readAsBytes(), allowMalformed: true));
  }

  static ({String name, ColourGrade grade, int strength}) read(String text) =>
      LookFile.read(text) ?? (throw const FormatException('not a look'));

  /// Puts [look] in a file, and hands that on: the phone asks where to, a
  /// computer in which folder. True once it has been saved on a computer.
  Future<bool> export(OwnLook look) async {
    final text = LookFile.write(
        name: look.name, grade: look.grade, strength: look.strength);
    final name = LookFile.fileNameOf(look.name);
    if (!isDesktop) {
      await _phone.invokeMethod<void>('share', {'name': name, 'text': text});
      return false;
    }
    var path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save the look',
      fileName: name,
      type: FileType.custom,
      allowedExtensions: const [LookFile.extension],
    );
    if (path == null) return false;
    if (!path.toLowerCase().endsWith('.${LookFile.extension}')) {
      path = '$path.${LookFile.extension}';
    }
    await File(path).writeAsString(text);
    return true;
  }
}
