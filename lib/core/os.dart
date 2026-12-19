/// The system the app runs on.
///
/// `dart:io`'s `Platform` throws in a browser, so code that also runs there
/// asks here instead.
library;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'os_io.dart' if (dart.library.js_interop) 'os_web.dart' as impl;

/// The app runs in a web browser.
const bool onWeb = kIsWeb;

abstract final class Os {
  static bool get isWindows => impl.isWindows;
  static bool get isMacOS => impl.isMacOS;
  static bool get isLinux => impl.isLinux;
  static bool get isAndroid => impl.isAndroid;
  static bool get isIOS => impl.isIOS;

  /// The processor is 64-bit ARM.
  static bool get isArm64 => impl.isArm64;

  /// Lower-case name of the system ("windows", "android", ... or "web").
  static String get name => impl.name;

  /// The process's environment; empty in a browser.
  static Map<String, String> get environment => impl.environment;

  /// This computer's name on the network; empty in a browser.
  static String get hostname => impl.hostname;
}
