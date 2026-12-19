import 'package:path/path.dart' as p;

import '../core/fs.dart';
import 'download_io.dart' if (dart.library.js_interop) 'download_web.dart' as impl;

/// Whether files can be handed to the browser's downloads (only in a web
/// page: elsewhere they are already on the disk).
bool get canDownload => impl.canDownload;

/// Gives the file at [path] to the browser, which saves it in the
/// visitor's downloads under its own name.
Future<void> downloadFile(String path) async => impl.downloadBytes(p.basename(path), await fs.file(path).readAsBytes());

/// Each of [paths] in turn (browsers may ask once whether a page may
/// download several files).
Future<void> downloadFiles(Iterable<String> paths) async {
  for (final path in paths) {
    await downloadFile(path);
  }
}
