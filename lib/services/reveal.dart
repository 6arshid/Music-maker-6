import 'dart:io' show Process;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../core/fs.dart';
import '../core/os.dart';
import 'download.dart';

typedef RevealFile = Future<void> Function(String path);

/// Opens the system file manager at [path] (the file selected where the
/// platform can do that). A web page has none: it downloads the file.
Future<void> revealInFolder(String path) async {
  try {
    if (onWeb) {
      if (fs.file(path).existsSync()) await downloadFile(path);
    } else if (Os.isWindows) {
      // Explorer exits with 1 even when it worked.
      await Process.run('explorer.exe', ['/select,', p.normalize(path)]);
    } else if (Os.isMacOS) {
      await Process.run('open', ['-R', path]);
    } else {
      await launchUrl(Uri.directory(p.dirname(path)));
    }
  } on Exception {
    // Nothing to show: the files are where the dialog said.
  }
}

/// Opens [folder] itself in the system file manager (nothing in a web
/// page).
Future<void> openInFileManager(String folder) async {
  try {
    if (onWeb) {
      return;
    } else if (Os.isWindows) {
      await Process.run('explorer.exe', [p.normalize(folder)]);
    } else if (Os.isMacOS) {
      await Process.run('open', [folder]);
    } else {
      await launchUrl(Uri.directory(folder));
    }
  } on Exception {
    // Nothing to show: the dialog says where it is.
  }
}

/// Overridden in tests.
final revealFileProvider = Provider<RevealFile>((ref) => revealInFolder);
final openFolderProvider = Provider<RevealFile>((ref) => openInFileManager);
