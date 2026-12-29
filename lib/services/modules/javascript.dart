/// JavaScriptCore, the JavaScript engine that comes with iOS, through the
/// functions it has for C. Nothing of it is part of the app.
///
/// Windows has no such engine. There the app brings QuickJS, which
/// `windows/scripts/engine.c` gives the same functions.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// What went wrong in a script, in the words of the engine.
class JavaScriptError implements Exception {
  const JavaScriptError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A place for one script to run in. It has the language itself and nothing
/// else: no network, no files and no clock. All it can do is hand words to
/// [onCall].
///
/// It belongs to the isolate that made it.
class JavaScript {
  /// [onCall] may answer with some text. It must not throw.
  JavaScript(
    DynamicLibrary library, {
    required String? Function(List<String> words) onCall,
    this.timeLimit = const Duration(seconds: 10),
  }) : _c = _Functions(library) {
    // Unless each script brings a group of its own, iOS puts them all into one,
    // because the app isn't linked with the engine. They would wait for each
    // other, and one that had to be stopped would call [_onLimit] in the isolate
    // of another, which ends the whole app.
    _group = _c.createGroup();
    _context = _c.createContext(_group, nullptr);
    _onCall = NativeCallable<_Callback>.isolateLocal(
      (_Ref _, _Ref _, _Ref _, int count, _Refs words, _Refs _) {
        final answer = onCall([
          for (var i = 0; i < count; i++) _textOf(words[i]) ?? '',
        ]);
        return answer == null ? nullptr : _valueOf(answer);
      },
    );
    _onLimit = NativeCallable<_LimitCallback>.isolateLocal(
      (_Ref _, _Ref _) => _isStopped = true,
      exceptionalReturn: true,
    );
    _c.setTimeLimit?.call(
      _group,
      timeLimit.inMilliseconds / Duration.millisecondsPerSecond,
      _onLimit.nativeFunction,
      nullptr,
    );
  }

  /// The places where iOS keeps it, and what lies beside the app on Windows.
  static const inApp = [
    '/System/Library/Frameworks/JavaScriptCore.framework/JavaScriptCore',
    'JavaScriptCore.framework/JavaScriptCore',
    'starumi_scripts.dll',
  ];

  /// Opens the first of [places] that is there.
  static DynamicLibrary open([List<String> places = inApp]) {
    for (final place in places) {
      try {
        return DynamicLibrary.open(place);
      } on ArgumentError {
        // It may be in the next one.
      }
    }
    throw const JavaScriptError('There is no JavaScript engine here');
  }

  final _Functions _c;

  /// How long a script may go on without a pause. An endless loop would
  /// otherwise never give the isolate back.
  final Duration timeLimit;

  late final _Ref _group;
  late final _Ref _context;
  late final NativeCallable<_Callback> _onCall;
  late final NativeCallable<_LimitCallback> _onLimit;
  _Ref _listener = nullptr;
  bool _isStopped = false;

  /// Runs [code].
  void run(String code) => _evaluate(code);

  /// Runs [code], which is a function. It gets the way to [onCall] and returns
  /// another function, the one that [tell] calls from then on.
  void connect(String code) {
    final make = _objectOf(_evaluate(code));
    _c.protect(_context, make);
    try {
      final way = _c.makeFunction(_context, nullptr, _onCall.nativeFunction);
      _listener = _objectOf(_call(make, [way]));
      _c.protect(_context, _listener);
    } finally {
      _c.unprotect(_context, make);
    }
  }

  /// Hands [words] to the script. What the script had to wait with is done by
  /// the time this returns.
  void tell(List<String> words) {
    // They have to be safe from the garbage collector until all are there.
    final values = <_Ref>[];
    try {
      for (final word in words) {
        final value = _valueOf(word);
        _c.protect(_context, value);
        values.add(value);
      }
      _call(_listener, values);
    } finally {
      for (final value in values) {
        _c.unprotect(_context, value);
      }
    }
  }

  /// Gives everything back. Nothing works after this.
  void close() {
    if (_listener != nullptr) _c.unprotect(_context, _listener);
    _c
      ..releaseContext(_context)
      ..releaseGroup(_group);
    _onCall.close();
    _onLimit.close();
  }

  _Ref _evaluate(String code) {
    final text = _stringOf(code);
    try {
      return _watched((problem) =>
          _c.evaluate(_context, text, nullptr, nullptr, 1, problem));
    } finally {
      _c.releaseString(text);
    }
  }

  _Ref _call(_Ref function, List<_Ref> values) {
    final all = calloc<_Ref>(values.length + 1);
    try {
      for (final (i, value) in values.indexed) {
        all[i] = value;
      }
      return _watched((problem) => _c.call(
          _context, function, nullptr, values.length, all, problem));
    } finally {
      calloc.free(all);
    }
  }

  /// Fails with what [work] says went wrong.
  _Ref _watched(_Ref Function(_Refs problem) work) {
    final problem = calloc<_Ref>();
    _isStopped = false;
    try {
      final value = work(problem);
      // It is also stopped in what comes after a pause, which says nothing.
      if (_isStopped) {
        throw const JavaScriptError('The script went on for too long');
      }
      if (problem.value != nullptr) {
        throw JavaScriptError(_describe(problem.value));
      }
      return value;
    } finally {
      calloc.free(problem);
    }
  }

  String _describe(_Ref problem) {
    final text = _textOf(problem) ?? 'Unknown error';
    if (!_c.isObject(_context, problem)) return text;
    final name = _stringOf('line');
    final line = _c.getProperty(_context, problem, name, nullptr);
    _c.releaseString(name);
    final number = line == nullptr ? null : int.tryParse(_textOf(line) ?? '');
    return number == null ? text : '$text (line $number)';
  }

  _Ref _objectOf(_Ref value) {
    if (value == nullptr || !_c.isObject(_context, value)) {
      throw const JavaScriptError('The script isn\'t a function');
    }
    return value;
  }

  /// Has to be released.
  _Ref _stringOf(String text) {
    final units = text.codeUnits;
    final memory = malloc<Uint16>(units.length + 1);
    memory.asTypedList(units.length).setAll(0, units);
    final string = _c.createString(memory, units.length);
    malloc.free(memory);
    return string;
  }

  _Ref _valueOf(String text) {
    final string = _stringOf(text);
    final value = _c.makeString(_context, string);
    _c.releaseString(string);
    return value;
  }

  /// Null for what can't be written as text.
  String? _textOf(_Ref value) {
    final string = _c.toStringCopy(_context, value, nullptr);
    if (string == nullptr) return null;
    final text = String.fromCharCodes(
        _c.charactersOf(string).asTypedList(_c.lengthOf(string)));
    _c.releaseString(string);
    return text;
  }
}

typedef _Ref = Pointer<Void>;
typedef _Refs = Pointer<Pointer<Void>>;
typedef _Callback = _Ref Function(_Ref context, _Ref function, _Ref self,
    Size count, _Refs arguments, _Refs problem);
typedef _LimitCallback = Bool Function(_Ref context, _Ref data);

/// The functions of the engine that are needed here, by simpler names.
class _Functions {
  _Functions(DynamicLibrary library)
      : createGroup = library.lookupFunction<_Ref Function(), _Ref Function()>(
            'JSContextGroupCreate'),
        releaseGroup = library.lookupFunction<Void Function(_Ref),
            void Function(_Ref)>('JSContextGroupRelease'),
        createContext = library.lookupFunction<_Ref Function(_Ref, _Ref),
            _Ref Function(_Ref, _Ref)>('JSGlobalContextCreateInGroup'),
        releaseContext = library.lookupFunction<Void Function(_Ref),
            void Function(_Ref)>('JSGlobalContextRelease'),
        evaluate = library.lookupFunction<
            _Ref Function(_Ref, _Ref, _Ref, _Ref, Int, _Refs),
            _Ref Function(
                _Ref, _Ref, _Ref, _Ref, int, _Refs)>('JSEvaluateScript'),
        makeFunction = library.lookupFunction<
            _Ref Function(_Ref, _Ref, Pointer<NativeFunction<_Callback>>),
            _Ref Function(_Ref, _Ref, Pointer<NativeFunction<_Callback>>)>(
          'JSObjectMakeFunctionWithCallback',
        ),
        call = library.lookupFunction<
            _Ref Function(_Ref, _Ref, _Ref, Size, _Refs, _Refs),
            _Ref Function(_Ref, _Ref, _Ref, int, _Refs,
                _Refs)>('JSObjectCallAsFunction'),
        getProperty = library.lookupFunction<
            _Ref Function(_Ref, _Ref, _Ref, _Refs),
            _Ref Function(_Ref, _Ref, _Ref, _Refs)>('JSObjectGetProperty'),
        isObject = library.lookupFunction<Bool Function(_Ref, _Ref),
            bool Function(_Ref, _Ref)>('JSValueIsObject'),
        protect = library.lookupFunction<Void Function(_Ref, _Ref),
            void Function(_Ref, _Ref)>('JSValueProtect'),
        unprotect = library.lookupFunction<Void Function(_Ref, _Ref),
            void Function(_Ref, _Ref)>('JSValueUnprotect'),
        makeString = library.lookupFunction<_Ref Function(_Ref, _Ref),
            _Ref Function(_Ref, _Ref)>('JSValueMakeString'),
        toStringCopy = library.lookupFunction<
            _Ref Function(_Ref, _Ref, _Refs),
            _Ref Function(_Ref, _Ref, _Refs)>('JSValueToStringCopy'),
        createString = library.lookupFunction<
            _Ref Function(Pointer<Uint16>, Size),
            _Ref Function(
                Pointer<Uint16>, int)>('JSStringCreateWithCharacters'),
        releaseString = library.lookupFunction<Void Function(_Ref),
            void Function(_Ref)>('JSStringRelease'),
        lengthOf = library.lookupFunction<Size Function(_Ref),
            int Function(_Ref)>('JSStringGetLength'),
        charactersOf = library.lookupFunction<
            Pointer<Uint16> Function(_Ref),
            Pointer<Uint16> Function(_Ref)>('JSStringGetCharactersPtr'),
        // Apple has it in every iOS, but doesn't write about it. Scripts work
        // without it as well, only that nothing stops an endless one.
        setTimeLimit =
            library.providesSymbol('JSContextGroupSetExecutionTimeLimit')
                ? library.lookupFunction<
                    Void Function(_Ref, Double,
                        Pointer<NativeFunction<_LimitCallback>>, _Ref),
                    void Function(_Ref, double,
                        Pointer<NativeFunction<_LimitCallback>>, _Ref)>(
                    'JSContextGroupSetExecutionTimeLimit',
                  )
                : null;

  final _Ref Function() createGroup;
  final void Function(_Ref group) releaseGroup;
  final _Ref Function(_Ref group, _Ref kind) createContext;
  final void Function(_Ref context) releaseContext;
  final _Ref Function(_Ref context, _Ref code, _Ref self, _Ref name, int line,
      _Refs problem) evaluate;
  final _Ref Function(_Ref context, _Ref name,
      Pointer<NativeFunction<_Callback>> callback) makeFunction;
  final _Ref Function(_Ref context, _Ref function, _Ref self, int count,
      _Refs arguments, _Refs problem) call;
  final _Ref Function(_Ref context, _Ref object, _Ref name, _Refs problem)
      getProperty;
  final bool Function(_Ref context, _Ref value) isObject;
  final void Function(_Ref context, _Ref value) protect;
  final void Function(_Ref context, _Ref value) unprotect;
  final _Ref Function(_Ref context, _Ref string) makeString;
  final _Ref Function(_Ref context, _Ref value, _Refs problem) toStringCopy;
  final _Ref Function(Pointer<Uint16> characters, int length) createString;
  final void Function(_Ref string) releaseString;
  final int Function(_Ref string) lengthOf;
  final Pointer<Uint16> Function(_Ref string) charactersOf;
  final void Function(_Ref group, double seconds,
      Pointer<NativeFunction<_LimitCallback>> callback, _Ref data)?
      setTimeLimit;
}
