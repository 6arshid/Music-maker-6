import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/os.dart';
import 'dpapi_io.dart' if (dart.library.js_interop) 'dpapi_web.dart';

/// Keys in the settings file, readable only for this user on this computer
/// (DPAPI of Windows). Elsewhere they are kept as they are.
class SecretStore {
  const SecretStore();

  static const _mark = 'dpapi:';

  bool isSealed(String stored) => stored.startsWith(_mark);

  /// What to write for [secret]; null when it cannot be protected, and then
  /// it should not be written at all.
  String? seal(String secret) {
    if (secret.isEmpty || !Os.isWindows) return secret;
    final sealed = dpapi('CryptProtectData', utf8.encode(secret));
    return sealed == null ? null : '$_mark${base64Encode(sealed)}';
  }

  /// The secret in [stored]. Null when it was sealed by another user or on
  /// another computer.
  String? open(String stored) {
    if (!isSealed(stored)) return stored;
    if (!Os.isWindows) return null;
    try {
      final plain = dpapi('CryptUnprotectData', base64Decode(stored.substring(_mark.length)));
      return plain == null ? null : utf8.decode(plain);
    } on FormatException {
      return null;
    }
  }
}

final secretStoreProvider = Provider<SecretStore>((ref) => const SecretStore());
