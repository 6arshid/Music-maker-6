import 'dart:typed_data';

const canDownload = false;

/// Outside a browser the file is already on the disk.
Future<void> downloadBytes(String name, Uint8List bytes) async {}
