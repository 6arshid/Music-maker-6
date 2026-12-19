import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const canDownload = true;

/// A hidden link to the bytes, clicked: the browser saves them as [name].
Future<void> downloadBytes(String name, Uint8List bytes) async {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream'));
  final url = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = url
    ..download = name
    ..style.display = 'none';
  web.document.body?.append(link);
  link.click();
  link.remove();
  // The download has taken its copy by then.
  Future<void>.delayed(const Duration(minutes: 1), () => web.URL.revokeObjectURL(url));
}
