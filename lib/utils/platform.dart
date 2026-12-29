import 'dart:io';

import 'package:flutter/foundation.dart';

/// Whether the app runs in a window of a computer, with a mouse and a keyboard.
///
/// That is Windows. Tests run on computers too, and see the app as on a phone
/// unless they change this. `--dart-define=desktop=true` tries it elsewhere.
bool get isDesktop => _isDesktop;
bool _isDesktop =
    !kIsWeb && Platform.isWindows || const bool.fromEnvironment('desktop');

@visibleForTesting
set isDesktop(bool value) => _isDesktop = value;

/// What people call the thing in front of them.
String get thisDevice => isDesktop ? 'this PC' : 'this iPhone';
