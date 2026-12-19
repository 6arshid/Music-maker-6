import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'app_dirs.dart';
import 'fs.dart';

/// Errors nobody caught, written to a file on this computer, for a report
/// the user may want to send. The app itself sends nothing.
class ErrorLog {
  ErrorLog(String folder, {this.maxBytes = 256 * 1024, DateTime Function()? now})
    : file = fs.file(p.join(folder, 'errors.log')),
      _now = now ?? DateTime.now;

  final File file;

  /// A full file becomes `errors.old.log`, in place of the one before.
  final int maxBytes;
  final DateTime Function() _now;

  /// An error in painting comes back with every frame.
  static const maxPerRun = 200;
  int _written = 0;
  String? _last;

  /// Takes what Flutter and the Dart side leave uncaught; both go on to
  /// where they went before.
  void attach() {
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      if (!details.silent) write(details.exception, details.stack, doing: details.context?.toDescription());
      before?.call(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      write(error, stack);
      return false;
    };
  }

  void write(Object error, StackTrace? stack, {String? doing}) {
    final trace = '${stack ?? ''}'.trimRight().split('\n').take(40).join('\n');
    final entry = ['$error', if (doing != null) '($doing)', if (trace.isNotEmpty) trace].join('\n');
    if (_written >= maxPerRun || entry == _last) return;
    _last = entry;
    _written++;
    try {
      file.parent.createSync(recursive: true);
      if (file.existsSync() && file.lengthSync() > maxBytes) {
        file.renameSync(p.join(file.parent.path, 'errors.old.log'));
      }
      file.writeAsStringSync('${_now().toIso8601String()}  $entry\n\n', mode: FileMode.append, flush: true);
    } on FileSystemException {
      // No room or no right to write: the app goes on without the log.
    }
  }
}

final errorLogProvider = Provider<ErrorLog>((ref) => ErrorLog(ref.watch(appDirsProvider).logs));
