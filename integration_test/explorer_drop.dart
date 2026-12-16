import 'dart:ffi';
import 'dart:ui' show Offset;

import 'package:ffi/ffi.dart';

/// Drags a file over the window of this process the way Explorer does: OLE
/// hands a data object to the drop target of the view. No mouse is moved.
class ExplorerDrag {
  ExplorerDrag(String path) : _data = _dataObject(path);

  static const copy = 1; // DROPEFFECT_COPY

  final Pointer<Void> _data;
  final Pointer<Void> _view = _findView();

  late final Pointer<Void> _target = using((arena) {
    final target = _user
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf16>),
          Pointer<Void> Function(Pointer<Void>, Pointer<Utf16>)
        >('GetPropW')(_view, 'OleDropTargetInterface'.toNativeUtf16(allocator: arena));
    if (target == nullptr) throw StateError('the view takes no drops');
    return target;
  });

  /// The effect Windows would show; places are in pixels of the view.
  int enter(Offset at) => _withData(3, at);
  int drop(Offset at) => _withData(6, at);

  int over(Offset at) => using((arena) {
    final effect = arena<Uint32>()..value = copy;
    final result = _method(_target, 4)
        .cast<NativeFunction<Int32 Function(Pointer<Void>, Uint32, Int64, Pointer<Uint32>)>>()
        .asFunction<int Function(Pointer<Void>, int, int, Pointer<Uint32>)>()(_target, 1, _screen(at), effect);
    return result == 0 ? effect.value : throw StateError('DragOver: $result');
  });

  void leave() => _method(
    _target,
    5,
  ).cast<NativeFunction<Int32 Function(Pointer<Void>)>>().asFunction<int Function(Pointer<Void>)>()(_target);

  void dispose() => _method(
    _data,
    2,
  ).cast<NativeFunction<Uint32 Function(Pointer<Void>)>>().asFunction<int Function(Pointer<Void>)>()(_data);

  int _withData(int index, Offset at) => using((arena) {
    final effect = arena<Uint32>()..value = copy;
    final result =
        _method(_target, index)
            .cast<NativeFunction<Int32 Function(Pointer<Void>, Pointer<Void>, Uint32, Int64, Pointer<Uint32>)>>()
            .asFunction<int Function(Pointer<Void>, Pointer<Void>, int, int, Pointer<Uint32>)>()(
          _target,
          _data,
          1,
          _screen(at),
          effect,
        );
    return result == 0 ? effect.value : throw StateError('drop target method $index: $result');
  });

  /// A POINTL on the screen; by value it travels as one 64-bit number.
  int _screen(Offset at) => using((arena) {
    final point = arena<Int32>(2);
    point[0] = at.dx.round();
    point[1] = at.dy.round();
    _user.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Int32>), int Function(Pointer<Void>, Pointer<Int32>)>(
      'ClientToScreen',
    )(_view, point);
    return (point[0] & 0xFFFFFFFF) | (point[1] << 32);
  });

  /// Method [index] of the COM object [object].
  static Pointer<Void> _method(Pointer<Void> object, int index) => object.cast<Pointer<Pointer<Void>>>().value[index];

  static final _user = DynamicLibrary.open('user32.dll');
  static final _shell = DynamicLibrary.open('shell32.dll');

  static Pointer<Void> _findView() => using((arena) {
    final find = _user
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Utf16>, Pointer<Utf16>),
          Pointer<Void> Function(Pointer<Void>, Pointer<Void>, Pointer<Utf16>, Pointer<Utf16>)
        >('FindWindowExW');
    final owner = _user
        .lookupFunction<Uint32 Function(Pointer<Void>, Pointer<Uint32>), int Function(Pointer<Void>, Pointer<Uint32>)>(
          'GetWindowThreadProcessId',
        );
    final self = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<Uint32 Function(), int Function()>('GetCurrentProcessId')();
    final frameClass = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16(allocator: arena);
    final process = arena<Uint32>();
    var frame = find(nullptr, nullptr, frameClass, nullptr);
    while (frame != nullptr) {
      owner(frame, process);
      // The view is the only child of the frame.
      if (process.value == self) return find(frame, nullptr, nullptr, nullptr);
      frame = find(nullptr, frame, frameClass, nullptr);
    }
    throw StateError('this process has no window');
  });

  /// What Explorer itself drags: the folder of the file makes it.
  static Pointer<Void> _dataObject(String path) => using((arena) {
    Pointer<Uint8> id(int first) {
      final bytes = [first & 0xFF, first >> 8 & 0xFF, first >> 16, 0, 0, 0, 0, 0, 0xC0, 0, 0, 0, 0, 0, 0, 0x46];
      return arena<Uint8>(16)..asTypedList(16).setAll(0, bytes);
    }

    void check(String what, int result) {
      if (result != 0) throw StateError('$what: $result');
    }

    final item = arena<Pointer<Void>>();
    check(
      path,
      _shell.lookupFunction<
        Int32 Function(Pointer<Utf16>, Pointer<Void>, Pointer<Pointer<Void>>, Uint32, Pointer<Uint32>),
        int Function(Pointer<Utf16>, Pointer<Void>, Pointer<Pointer<Void>>, int, Pointer<Uint32>)
      >('SHParseDisplayName')(path.toNativeUtf16(allocator: arena), nullptr, item, 0, nullptr),
    );
    final folder = arena<Pointer<Void>>();
    final child = arena<Pointer<Void>>();
    check(
      'SHBindToParent',
      _shell.lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>, Pointer<Pointer<Void>>),
        int Function(Pointer<Void>, Pointer<Uint8>, Pointer<Pointer<Void>>, Pointer<Pointer<Void>>)
      >('SHBindToParent')(item.value, id(0x214E6), folder, child), // IID_IShellFolder
    );
    final data = arena<Pointer<Void>>();
    check(
      'GetUIObjectOf',
      _method(folder.value, 10)
          .cast<
            NativeFunction<
              Int32 Function(
                Pointer<Void>,
                Pointer<Void>,
                Uint32,
                Pointer<Pointer<Void>>,
                Pointer<Uint8>,
                Pointer<Void>,
                Pointer<Pointer<Void>>,
              )
            >
          >()
          .asFunction<
            int Function(
              Pointer<Void>,
              Pointer<Void>,
              int,
              Pointer<Pointer<Void>>,
              Pointer<Uint8>,
              Pointer<Void>,
              Pointer<Pointer<Void>>,
            )
          >()(folder.value, nullptr, 1, child, id(0x10E), nullptr, data), // IID_IDataObject
    );
    return data.value;
  });
}
