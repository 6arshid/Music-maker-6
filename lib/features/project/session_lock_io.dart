import 'dart:io' show pid;

import '../../core/fs.dart';
import 'session_lock.dart';

/// Tells this app's sessions from those of another one.
String get sessionTag => '$pid';

/// Holds session [id] through its lock file at [path]; null when it cannot.
Future<SessionLock?> holdSession(String id, String path) async {
  try {
    final f = fs.file(path).openSync(mode: FileMode.write);
    f.writeStringSync(sessionTag);
    f.lockSync(FileLock.exclusive, 0, 1);
    return _FileLock(f);
  } on FileSystemException {
    return null;
  }
}

/// Of the sessions in [lockFiles] (id → lock file), those a running app
/// holds.
Future<Set<String>> sessionsHeld(Map<String, String> lockFiles) async => {
  for (final MapEntry(key: id, value: path) in lockFiles.entries)
    if (_held(path)) id,
};

bool _held(String path) {
  RandomAccessFile? f;
  try {
    f = fs.file(path).openSync(mode: FileMode.append);
    f.lockSync(FileLock.exclusive, 0, 1);
    f.unlockSync(0, 1);
    return false;
  } on FileSystemException {
    return true;
  } finally {
    try {
      f?.closeSync();
    } on FileSystemException {
      // Already closed.
    }
  }
}

class _FileLock implements SessionLock {
  _FileLock(this._file);

  final RandomAccessFile _file;

  @override
  void release() {
    try {
      _file.unlockSync(0, 1);
      _file.closeSync();
    } on FileSystemException {
      // Ending the process lets go of it anyway.
    }
  }
}
