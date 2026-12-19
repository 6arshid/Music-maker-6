import 'dart:typed_data';

import 'fs.dart';

/// Somewhere files are kept by path (the browser's IndexedDB).
abstract interface class FileStore {
  Future<Map<String, Uint8List>> loadAll();
  Future<void> put(String path, Uint8List bytes);
  Future<void> delete(String path);
}

/// Keeps a [FileStore] in step with the files under [root] of a file
/// system that lives in memory: [restore] fills the file system from the
/// store, [sync] writes what changed since and deletes what is gone.
///
/// A file counts as changed when its size or time of change differs from
/// when it was last stored. The size and time are read before the content,
/// so a file written meanwhile is stored again by the next [sync]. Browser
/// clocks may only count milliseconds: a file changed in the last few is
/// looked at again next time, in case it changes again within the same
/// tick and keeps its size.
class DiskMirror {
  DiskMirror(this.fileSystem, this.store, {this.root = '/mm6'});

  final FileSystem fileSystem;
  final FileStore store;
  final String root;

  final _stored = <String, (int, int)>{};

  /// The mark of a file stored too soon after it changed.
  static const _recheck = (-1, -1);
  Future<int>? _running;

  (int, int) _mark(File f) {
    final s = f.statSync();
    return (s.size, s.modified.microsecondsSinceEpoch);
  }

  /// Puts every stored file back; returns how many there were.
  Future<int> restore() async {
    final all = await store.loadAll();
    for (final MapEntry(key: path, value: bytes) in all.entries) {
      if (!fileSystem.path.isWithin(root, path)) continue;
      final f = fileSystem.file(path);
      f.parent.createSync(recursive: true);
      f.writeAsBytesSync(bytes);
      _stored[path] = _mark(f);
    }
    return all.length;
  }

  /// Stores what changed; returns how many files were written or deleted.
  /// Calls while one runs wait for it and do not start another.
  Future<int> sync() => _running ??= _sync().whenComplete(() => _running = null);

  Future<int> _sync() async {
    var changed = 0;
    final here = <String>{};
    final dir = fileSystem.directory(root);
    final files = dir.existsSync()
        ? dir.listSync(recursive: true, followLinks: false).whereType<File>().toList()
        : const <File>[];
    for (final f in files) {
      here.add(f.path);
      final mark = _mark(f);
      if (_stored[f.path] == mark) continue;
      final Uint8List bytes;
      try {
        bytes = f.readAsBytesSync();
      } on FileSystemException {
        continue; // deleted meanwhile
      }
      await store.put(f.path, bytes);
      final fresh = DateTime.now().microsecondsSinceEpoch - mark.$2 < 5000;
      _stored[f.path] = fresh ? _recheck : mark;
      changed++;
    }
    for (final gone in _stored.keys.where((p) => !here.contains(p)).toList()) {
      await store.delete(gone);
      _stored.remove(gone);
      changed++;
    }
    return changed;
  }
}
