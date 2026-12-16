import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Keys in the settings file, readable only for this user on this computer
/// (DPAPI of Windows). Elsewhere they are kept as they are.
class SecretStore {
  const SecretStore();

  static const _mark = 'dpapi:';

  bool isSealed(String stored) => stored.startsWith(_mark);

  /// What to write for [secret]; null when it cannot be protected, and then
  /// it should not be written at all.
  String? seal(String secret) {
    if (secret.isEmpty || !Platform.isWindows) return secret;
    final sealed = _crypt('CryptProtectData', utf8.encode(secret));
    return sealed == null ? null : '$_mark${base64Encode(sealed)}';
  }

  /// The secret in [stored]. Null when it was sealed by another user or on
  /// another computer.
  String? open(String stored) {
    if (!isSealed(stored)) return stored;
    if (!Platform.isWindows) return null;
    try {
      final plain = _crypt('CryptUnprotectData', base64Decode(stored.substring(_mark.length)));
      return plain == null ? null : utf8.decode(plain);
    } on FormatException {
      return null;
    }
  }

  /// Both functions take the same arguments; only the two blobs are used.
  static Uint8List? _crypt(String function, Uint8List input) => using((arena) {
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

  static const _noDialogs = 1; // CRYPTPROTECT_UI_FORBIDDEN
}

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

final secretStoreProvider = Provider<SecretStore>((ref) => const SecretStore());
