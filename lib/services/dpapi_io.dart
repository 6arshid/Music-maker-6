import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Windows' DPAPI: [function] is `CryptProtectData` or
/// `CryptUnprotectData`. Both take the same arguments; only the two blobs
/// are used.
Uint8List? dpapi(String function, Uint8List input) => using((arena) {
  final crypt = DynamicLibrary.open('crypt32.dll').lookupFunction<_CryptC, _CryptDart>(function);
  final bytes = arena<Uint8>(input.length + 1)..asTypedList(input.length).setAll(0, input);
  final from = arena<_Blob>();
  from.ref
    ..size = input.length
    ..data = bytes;
  final to = arena<_Blob>();
  to.ref
    ..size = 0
    ..data = nullptr;
  if (crypt(from, nullptr, nullptr, nullptr, nullptr, _noDialogs, to) == 0) return null;
  final result = Uint8List.fromList(to.ref.data.asTypedList(to.ref.size));
  DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Pointer<Void> Function(Pointer<Void>), Pointer<Void> Function(Pointer<Void>)>('LocalFree')
      .call(to.ref.data.cast());
  return result;
});

const _noDialogs = 1; // CRYPTPROTECT_UI_FORBIDDEN

/// DATA_BLOB
final class _Blob extends Struct {
  @Uint32()
  external int size;
  external Pointer<Uint8> data;
}

typedef _CryptC = Int32 Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_Blob>,
);
typedef _CryptDart = int Function(
  Pointer<_Blob>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_Blob>,
);
