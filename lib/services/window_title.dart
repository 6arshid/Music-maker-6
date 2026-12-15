import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The native window title, set through the runner's `mm6/window` channel
/// (Windows). Elsewhere, and in tests, the call quietly does nothing.
class WindowTitle {
  static const _channel = MethodChannel('mm6/window');
  String? _last;

  /// The title last asked for.
  String? get current => _last;

  Future<void> set(String title) async {
    if (title == _last) return;
    _last = title;
    try {
      await _channel.invokeMethod<void>('setTitle', title);
    } on MissingPluginException {
      // No runner support on this platform.
    } on PlatformException {
      // The window is closing.
    }
  }
}

final windowTitleProvider = Provider<WindowTitle>((ref) => WindowTitle());
