import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/modules/javascript.dart';
import 'package:kazumi/services/modules/module_failure.dart';
import 'package:kazumi/services/modules/module_web.dart';
import 'package:kazumi/services/modules/script_world.dart';
import 'package:kazumi/utils/private_text.dart';

/// Gets what a script asks a site for.
typedef AskSite = Future<ModuleAnswer> Function(ModuleRequest request);

/// Starts a script and gives it a way to ask.
typedef StartScript = Future<ModuleEngine> Function(String script,
    {required AskSite ask, required String name});

/// Runs the script of a module.
abstract interface class ModuleEngine {
  /// The functions of a module that the script has. Each says whether it is an
  /// asynchronous one.
  Map<String, bool> get functions;

  /// What the script has asked for and Starumi doesn't have. Whoever calls it
  /// may empty this first.
  Set<String> get lacks;

  /// The last mistake that the script has written down, without addresses.
  /// Whoever calls it may empty this first.
  String? complaint;

  /// Whether it can still be called.
  bool get isRunning;

  /// Calls one of the [functions] and returns what it says, as JSON unless it
  /// is text already. Fails with a [ModuleFailure].
  Future<String> call(String function, List<Object?> words);

  void close();
}

/// Runs a script in an isolate of its own, so that nothing it does holds up the
/// app. It gets to nothing but what is in [scriptWorld], and asks for
/// everything else through this isolate.
class ScriptEngine implements ModuleEngine {
  ScriptEngine._(this.name, this._ask, this._patience);

  /// Fails with a [ModuleFailure] when [script] can't be run.
  static Future<ScriptEngine> start(
    String script, {
    required AskSite ask,
    String name = 'module',
    List<String> engines = JavaScript.onPhone,
    Duration timeLimit = const Duration(seconds: 10),
    Duration patience = const Duration(seconds: 60),
  }) async {
    final engine = ScriptEngine._(name, ask, patience);
    engine._fromRoom.listen(engine._hear);
    final out = engine._fromRoom.sendPort;
    await Isolate.spawn(
      _ScriptRoom.open,
      (out: out, script: script, engines: engines, timeLimit: timeLimit),
      debugName: name,
      onError: out,
      onExit: out,
    );
    await engine._ready.future;
    return engine;
  }

  final String name;
  final AskSite _ask;
  final Duration _patience;

  final _fromRoom = ReceivePort();
  final _ready = Completer<void>();
  SendPort? _toRoom;
  final _calls = <int, Completer<String>>{};
  var _lastCall = 0;

  @override
  Map<String, bool> functions = const {};

  @override
  final lacks = <String>{};

  @override
  String? complaint;

  @override
  bool get isRunning => _toRoom != null;

  @override
  Future<String> call(String function, List<Object?> words) {
    final room = _toRoom;
    if (room == null) return Future.error(_gone);
    final id = ++_lastCall;
    final call = _calls[id] = Completer<String>();
    room.send(_Call(id, function, jsonEncode(words)));
    return call.future.timeout(_patience, onTimeout: () {
      _calls.remove(id);
      throw const ModuleFailure('The module takes too long to answer. '
          'Try again');
    });
  }

  @override
  void close() {
    _toRoom?.send(const _Close());
    _toRoom = null;
  }

  static const _gone = ModuleFailure('The module has stopped. Try again');

  void _hear(Object? word) {
    switch (word) {
      case _Ready(:final way, :final functions):
        _toRoom = way;
        this.functions = functions;
        _ready.complete();
      case _Refused(:final reason):
        _ready.completeError(
            ModuleFailure('The script of the module can\'t be run: $reason'));
      case _Asks():
        unawaited(_answer(word));
      case _Done(:final call, :final text):
        _calls.remove(call)?.complete(text);
      case _Failed(:final call, :final reason):
        _calls.remove(call)?.completeError(ModuleFailure(reason));
      case _Lacks(:final name):
        lacks.add(name);
      case _Says(:final level, :final text):
        _log(level, text);
      // It has come to an end, with or without a mistake.
      case final end:
        if (end != null) {
          KazumiLogger().e('ScriptEngine: $name has stopped',
              error: withoutAddresses('$end'));
        }
        _toRoom = null;
        if (!_ready.isCompleted) _ready.completeError(_gone);
        for (final call in _calls.values) {
          call.completeError(_gone);
        }
        _calls.clear();
        _fromRoom.close();
    }
  }

  Future<void> _answer(_Asks asked) async {
    Object answer;
    try {
      final found = await _ask(asked.request);
      answer = _Answer(
        asked.id,
        status: found.status,
        address: found.address,
        headers: found.headers,
        bytes: TransferableTypedData.fromList([found.bytes]),
        encoding: asked.encoding,
      );
    } on ModuleFailure catch (failure) {
      answer = _Refusal(asked.id, failure.message);
    } catch (e, stackTrace) {
      KazumiLogger().e('ScriptEngine: a request of $name failed',
          error: withoutAddresses('$e'), stackTrace: stackTrace);
      answer = _Refusal(asked.id, 'The request failed');
    }
    _toRoom?.send(answer);
  }

  /// Some scripts write down whole pages.
  static const _longest = 400;

  /// Many scripts write their mistakes down like everything else.
  static final _mistake = RegExp(r'\b(error|failed)\b', caseSensitive: false);

  void _log(String level, String text) {
    final shown = withoutAddresses(
        text.length > _longest ? '${text.substring(0, _longest)}…' : text);
    if (shown == null) return;
    if (level == 'error' || _mistake.hasMatch(shown)) complaint = shown;
    final line = '$name: $shown';
    switch (level) {
      case 'error':
        KazumiLogger().w(line);
      default:
        KazumiLogger().d(line);
    }
  }
}

/// The isolate in which a script runs.
class _ScriptRoom {
  _ScriptRoom(this._out);

  static void open(
    ({
      SendPort out,
      String script,
      List<String> engines,
      Duration timeLimit,
    }) start,
  ) =>
      _ScriptRoom(start.out)
          ._open(start.script, start.engines, start.timeLimit);

  final SendPort _out;
  final _in = ReceivePort();
  late final JavaScript _script;

  /// Those that aren't done, by the id the app has given them.
  final _calls = <int>{};
  final _timers = <int, Timer>{};

  /// What came back last, for a script that wants the bytes and not the text.
  final _bodies = <int, Uint8List>{};
  static const _mostBodies = 8;
  Completer<String>? _about;
  bool _isClosed = false;

  static const _functions = [
    'searchResults',
    'extractDetails',
    'extractEpisodes',
    'extractStreamUrl',
  ];

  Future<void> _open(
      String script, List<String> engines, Duration timeLimit) async {
    try {
      _script = JavaScript(JavaScript.open(engines),
          onCall: _hear, timeLimit: timeLimit);
    } on JavaScriptError catch (e) {
      _out.send(_Refused(e.message));
      _in.close();
      return;
    }
    try {
      _script
        ..connect(scriptWorld)
        ..run(script);
      final about = _about = Completer<String>();
      _script.tell(['about', '0', _functions.join(' ')]);
      final found = jsonDecode(await about.future) as Map;
      _out.send(_Ready(_in.sendPort, {
        for (final MapEntry(:key, :value) in found.entries)
          '$key': value == 'AsyncFunction',
      }));
      await _listen();
    } on JavaScriptError catch (e) {
      _out.send(_Refused(e.message));
    }
    _isClosed = true;
    _in.close();
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _script.close();
  }

  /// Until somebody closes it.
  Future<void> _listen() async {
    await for (final word in _in) {
      switch (word) {
        case _Call(:final id, :final function, :final words):
          _calls.add(id);
          _tell(['call', '$id', function, words]);
        case _Answer():
          _take(word);
        case _Refusal(:final id, :final reason):
          _tell(['refuse', '$id', reason]);
        case _Close():
          _in.close();
      }
    }
  }

  void _take(_Answer answer) {
    final bytes = answer.bytes.materialize().asUint8List();
    final found = ModuleAnswer(
      status: answer.status,
      address: answer.address,
      headers: answer.headers,
      bytes: bytes,
    );
    _bodies[answer.id] = bytes;
    if (_bodies.length > _mostBodies) _bodies.remove(_bodies.keys.first);
    _tell([
      'answer',
      '${answer.id}',
      '${found.status}',
      '${found.address}',
      jsonEncode(found.headers),
      found.text(encoding: answer.encoding),
    ]);
  }

  void _tell(List<String> words) {
    if (_isClosed) return;
    try {
      _script.tell(words);
    } on JavaScriptError catch (e) {
      // It had to be stopped halfway, and nobody knows what is left of it. The
      // app starts it anew.
      for (final call in _calls.toList()) {
        _finish(call, _Failed(call, e.message));
      }
      _in.close();
    }
  }

  void _finish(int call, Object word) {
    if (!_calls.remove(call)) return;
    _out.send(word);
    if (_calls.isEmpty) _bodies.clear();
  }

  /// Called by the script while it runs, so it can't be told anything here.
  String? _hear(List<String> words) {
    switch (words) {
      case ['log', final level, final text]:
        _out.send(_Says(level, text));
      case ['wait', final id, final pause]:
        final timer = int.parse(id);
        _timers[timer] = Timer(
          Duration(milliseconds: double.parse(pause).round()),
          () {
            _timers.remove(timer);
            _tell(['ring', id]);
          },
        );
      case ['stop', final id]:
        _timers.remove(int.parse(id))?.cancel();
      case ['encode', final text]:
        return base64.encode(utf8.encode(text));
      case ['decode', final text]:
        return _decode(text);
      case ['bytes', final id]:
        final bytes = _bodies[int.parse(id)];
        return bytes == null ? null : String.fromCharCodes(bytes);
      case ['ask', final id, final request]:
        _request(int.parse(id), request);
      case ['lacks', final name]:
        _out.send(_Lacks(name));
      case ['done', '0', final text]:
        _about?.complete(text);
      case ['done', final call, final text]:
        _finish(int.parse(call), _Done(int.parse(call), text));
      case ['failed', final call, final reason, final line]:
        _out.send(_Says('error', line.isEmpty ? reason : '$reason (line $line)'));
        _finish(int.parse(call), _Failed(int.parse(call), reason));
    }
    return null;
  }

  static final _space = RegExp(r'\s');

  /// The text that is in Base64, or its bytes as letters when it isn't text.
  static String? _decode(String text) {
    final Uint8List bytes;
    try {
      bytes = base64.decode(base64.normalize(text.replaceAll(_space, '')));
    } on FormatException {
      return null;
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return String.fromCharCodes(bytes);
    }
  }

  void _request(int id, String text) {
    final json = jsonDecode(text) as Map;
    final written = '${json['address']}'.trim();
    final address = Uri.tryParse(
        written.startsWith('//') ? 'https:$written' : written);
    if (address == null || address.host.isEmpty) {
      // It is still talking, and listens again afterwards.
      Timer.run(() =>
          _tell(['refuse', '$id', '“$written” isn\'t an address']));
      return;
    }
    _out.send(_Asks(
      id,
      ModuleRequest(
        address,
        method: '${json['method']}',
        headers: (json['headers'] as Map).cast(),
        body: json['body'] as String?,
        isJson: json['isJson'] == true,
        follows: json['follows'] == true,
      ),
      json['encoding'] as String?,
    ));
  }
}

// What the room says.

class _Ready {
  const _Ready(this.way, this.functions);

  final SendPort way;
  final Map<String, bool> functions;
}

class _Refused {
  const _Refused(this.reason);

  final String reason;
}

class _Asks {
  const _Asks(this.id, this.request, this.encoding);

  final int id;
  final ModuleRequest request;
  final String? encoding;
}

class _Done {
  const _Done(this.call, this.text);

  final int call;
  final String text;
}

class _Failed {
  const _Failed(this.call, this.reason);

  final int call;
  final String reason;
}

class _Lacks {
  const _Lacks(this.name);

  final String name;
}

class _Says {
  const _Says(this.level, this.text);

  final String level;
  final String text;
}

// What it is told.

class _Call {
  const _Call(this.id, this.function, this.words);

  final int id;
  final String function;

  /// As JSON.
  final String words;
}

class _Answer {
  const _Answer(
    this.id, {
    required this.status,
    required this.address,
    required this.headers,
    required this.bytes,
    required this.encoding,
  });

  final int id;
  final int status;
  final Uri address;
  final Map<String, String> headers;
  final TransferableTypedData bytes;
  final String? encoding;
}

class _Refusal {
  const _Refusal(this.id, this.reason);

  final int id;
  final String reason;
}

class _Close {
  const _Close();
}
