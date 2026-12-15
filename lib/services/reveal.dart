import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

typedef RevealFile = Future<void> Function(String path);

/// Opens the system file manager at [path] (the file selected where the
/// platform can do that).
Future<void> revealInFolder(String path) async {
  try {
    if (Platform.isWindows) {
      // Explorer exits with 1 even when it worked.
      await Process.run('explorer.exe', ['/select,', p.normalize(path)]);
    } else if (Platform.isMacOS) {
      await Process.run('open', ['-R', path]);
    } else {
      await launchUrl(Uri.directory(p.dirname(path)));
    }
  } on Exception {
    // Nothing to show: the files are where the dialog said.
  }
}

/// Overridden in tests.
final revealFileProvider = Provider<RevealFile>((ref) => revealInFolder);
