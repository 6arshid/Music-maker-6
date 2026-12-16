import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The runner's `mm6/window` channel (Windows). Elsewhere, and in tests,
/// the calls quietly do nothing.
abstract final class _Runner {
  static const channel = MethodChannel('mm6/window');

  /// What the runner calls, by the name of the method.
  static final _handlers = <String, Object? Function(Object? arguments)>{};

  static void on(String method, Object? Function(Object? arguments) handler) {
    _handlers[method] = handler;
    channel.setMethodCallHandler(_handle);
  }

  static void off(Iterable<String> methods) {
    methods.forEach(_handlers.remove);
    if (_handlers.isEmpty) channel.setMethodCallHandler(null);
  }

  static Future<Object?> _handle(MethodCall call) async => switch (_handlers[call.method]) {
    final handler? => handler(call.arguments),
    null => throw MissingPluginException(),
  };

  static Future<T?> call<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null; // No runner support on this platform.
    } on PlatformException {
      return null; // The window is closing.
    }
  }
}

/// The title of the window of the app.
class NativeTitle {
  String? _last;

  /// The title last asked for.
  String? get current => _last;

  Future<void> set(String title) async {
    if (title == _last) return;
    _last = title;
    await _Runner.call<void>('setTitle', title);
  }
}

final nativeTitleProvider = Provider<NativeTitle>((ref) => NativeTitle());

/// Where the window is on the screens: left, top, right and bottom of the
/// window that is not maximized, then 1 for maximized or 0.
abstract final class NativePlacement {
  static Future<List<int>?> read() async {
    final place = await _Runner.call<List<Object?>>('placement');
    return place == null || place.length != 5 ? null : place.whereType<int>().toList();
  }

  /// Works until the window is shown for the first time. False when it stays
  /// where it is, because [place] is on no screen any more.
  static Future<bool> apply(List<int> place) async => await _Runner.call<bool>('setPlacement', place) ?? false;
}

/// Files dragged over the window from another program, with the pointer in
/// physical pixels of the view.
abstract interface class FileDragListener {
  /// Whether they would be taken at [at].
  bool onFileDrag(List<String> paths, Offset at);
  void onFileDragLeave();
  void onFileDrop(List<String> paths, Offset at);
}

abstract final class NativeFileDrag {
  static FileDragListener? _listener;

  static void listen(FileDragListener listener) {
    _listener = listener;
    _Runner.on(
      'fileDrag',
      (a) => switch (_files(a)) {
        (final paths, final at) => listener.onFileDrag(paths, at),
        null => false,
      },
    );
    _Runner.on('fileDragLeave', (_) {
      listener.onFileDragLeave();
      return null;
    });
    _Runner.on('fileDrop', (a) {
      if (_files(a) case (final paths, final at)) listener.onFileDrop(paths, at);
      return null;
    });
  }

  /// Nothing happens when another listener has come meanwhile.
  static void stop(FileDragListener listener) {
    if (_listener != listener) return;
    _listener = null;
    _Runner.off(const ['fileDrag', 'fileDragLeave', 'fileDrop']);
  }

  static (List<String>, Offset)? _files(Object? arguments) => switch (arguments) {
    {'paths': final List<Object?> paths, 'x': final double x, 'y': final double y} => (
      paths.whereType<String>().toList(),
      Offset(x, y),
    ),
    _ => null,
  };
}

/// Whether animations are switched off in Windows (Settings ›
/// Accessibility › Visual effects). Flutter does not pass that on.
final reduceMotionProvider = NotifierProvider<ReduceMotion, bool>(ReduceMotion.new);

class ReduceMotion extends Notifier<bool> {
  @override
  bool build() {
    _Runner.on('reduceMotion', _set);
    ref.onDispose(() => _Runner.off(['reduceMotion']));
    _Runner.call<bool>('reduceMotion').then(_set);
    return false;
  }

  Object? _set(Object? on) {
    if (ref.mounted && on is bool) state = on;
    return null;
  }
}
