import 'dart:typed_data';

/// A browser has no DPAPI: nothing can be sealed there.
Uint8List? dpapi(String function, Uint8List input) => null;
