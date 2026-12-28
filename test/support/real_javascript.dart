import 'dart:io';

import 'package:kazumi/services/modules/javascript.dart';
import 'package:kazumi/services/modules/module_engine.dart';

/// Where the engine of iOS is on this computer, null if it isn't there. A Mac
/// has it. For Linux, `docs/MODULES.md` says how to get it.
final String? javaScript = () {
  for (final place in [
    ?Platform.environment['JAVASCRIPTCORE'],
    ...JavaScript.onPhone,
    'libjavascriptcoregtk-4.1.so.0',
  ]) {
    try {
      JavaScript.open([place]);
      return place;
    } on JavaScriptError {
      continue;
    }
  }
  return null;
}();

/// Why a test that needs it is left out.
final Object needsJavaScript =
    javaScript == null ? 'JavaScriptCore isn\'t here' : false;

/// Runs a script like the app does, but with the engine of this computer.
Future<ScriptEngine> startScript(
  String script, {
  required AskSite ask,
  String name = 'test',
  Duration timeLimit = const Duration(seconds: 10),
  Duration patience = const Duration(seconds: 20),
}) =>
    ScriptEngine.start(
      script,
      ask: ask,
      name: name,
      engines: [javaScript!],
      timeLimit: timeLimit,
      patience: patience,
    );
