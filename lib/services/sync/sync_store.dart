import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/background.dart';
import '../../core/fs.dart';
import '../../core/os.dart';
import 'sync_files.dart';

enum SyncStoreError {
  /// The file is open in the app with another content.
  held,

  /// It is not what the other side thought it was: compare again.
  changed,

  /// What arrived is not what was announced.
  damaged,

  /// The disk is full, the folder cannot be written, the name is refused.
  failed,
}

class SyncStoreException implements Exception {
  const SyncStoreException(this.error, [this.detail = '']);
  final SyncStoreError error;
  final String detail;

  @override
  String toString() => 'SyncStoreException(${error.name}${detail.isEmpty ? '' : ': $detail'})';
}

/// A file that was replaced or removed by another device and is kept.
@immutable
class OlderVersion {
  const OlderVersion({required this.file, required this.path, required this.when, required this.size});

  /// Where it lies now.
  final String file;

  /// Its path on the wire (see [SyncFile]).
  final String path;
  final DateTime when;
  final int size;
}

/// The folders of this device, as the other devices see them. Every change
/// to the user's files that comes from outside goes through here.
///
/// A file is only replaced when it is still what the other side compared
/// with, and what it replaces is kept in [older] for [keepOlder].
class SyncStore {
  SyncStore({
    required this.roots,
    required this.cache,
    required this.older,
    required this.memory,
    this.isHeld,
    DateTime Function()? now,
    this.settle = const Duration(seconds: 2),
  }) : _now = now ?? DateTime.now;

  final Map<SyncFolder, String> roots;

  /// Where files arrive before they are complete.
  final String cache;

  /// Where replaced and removed files are kept.
  final String older;

  /// The file that remembers the hashes of files that did not change.
  final String memory;

  /// Whether the app has this file open, so that it must not change now.
  final bool Function(String file)? isHeld;

  /// A file younger than this may still be written to.
  final Duration settle;
  final DateTime Function() _now;

  static const keepOlder = Duration(days: 30);

  /// Files of 64 MB together are hashed without looking up.
  static const _batch = 64 * 1024 * 1024;

  Map<String, SyncFile>? _known;
  int _unsaved = 0;
  Future<void> _lock = Future.value();

  /// One change at a time: devices may send at the same time.
  Future<T> _alone<T>(Future<T> Function() work) {
    final done = _lock.then((_) => work());
    _lock = done.then((_) {}, onError: (Object _) {});
    return done;
  }

  /// The place of [path] on this disk. Null when it is in no folder.
  String? fileOf(String path) {
    if (!isSafeSyncPath(path)) return null;
    final root = roots[SyncFolder.of(path)];
    if (root == null) return null;
    final file = p.joinAll([root, ...path.split('/').skip(1)]);
    return p.isWithin(root, file) ? file : null;
  }

  /// The path on the wire of [file], or null when it is in no folder.
  String? pathOf(String file) {
    for (final e in roots.entries) {
      if (p.isWithin(e.value, file)) {
        return [e.key.wire, ...p.split(p.relative(file, from: e.value))].join('/');
      }
    }
    return null;
  }

  /// Looks at all files. Those with another size or date than the last time
  /// are read; [onProgress] says how far that is, in bytes.
  Future<SyncIndex> scan({void Function(int done, int total)? onProgress, bool Function()? stopped}) async {
    final known = _known ??= await _recall();
    final found = await inBackground(_lister(roots));
    final files = <String, SyncFile>{};
    final unsure = {...found.unsure};
    final toRead = <_Found>[];
    final fresh = _now().subtract(settle).millisecondsSinceEpoch;
    for (final f in found.files) {
      final key = syncKey(f.path);
      final k = known[key];
      if (k != null && k.path == f.path && k.size == f.size && k.modified == f.modified) {
        files[key] = k;
      } else if (f.modified > fresh && f.modified <= _now().millisecondsSinceEpoch) {
        unsure.add(key);
      } else {
        toRead.add(f);
      }
    }
    final total = toRead.fold(0, (n, f) => n + f.size);
    var done = 0;
    if (total > 0) onProgress?.call(0, total);
    for (var i = 0; i < toRead.length;) {
      if (stopped?.call() ?? false) break;
      final batch = <_Found>[];
      var bytes = 0;
      do {
        bytes += toRead[i].size;
        batch.add(toRead[i++]);
      } while (i < toRead.length && bytes + toRead[i].size <= _batch && batch.length < 200);
      final hashes = await inBackground(_hasher(batch));
      for (final (n, f) in batch.indexed) {
        final key = syncKey(f.path);
        if (hashes[n] case final hash?) {
          files[key] = known[key] = SyncFile(path: f.path, size: f.size, modified: f.modified, hash: hash);
        } else {
          unsure.add(key);
        }
      }
      done += bytes;
      onProgress?.call(done, total);
    }
    // What was not read because it was stopped is there all the same.
    for (final f in toRead) {
      if (!files.containsKey(syncKey(f.path))) unsure.add(syncKey(f.path));
    }
    if (total > 0 || known.length != files.length) {
      known.removeWhere((key, _) => !files.containsKey(key) && !unsure.contains(key));
      _unsaved++;
    }
    await flush();
    return SyncIndex(files: files, unsure: unsure, absent: found.absent);
  }

  /// Where the content [hash] collects until it is complete; [by] keeps
  /// apart what several devices send.
  File staged(String hash, [String by = '']) => fs.file(p.join(cache, '$hash${by.isEmpty ? '' : '-$by'}.part'));

  /// Throws what [accept] would throw now, before anything is sent.
  Future<void> check(SyncFile file, {String? replaces}) async {
    final target = fileOf(file.path);
    if (target == null) throw const SyncStoreException(SyncStoreError.failed, 'name');
    await _expect(file.path, target, replaces);
  }

  /// Puts the content that was collected for [file] in its place. [replaces]
  /// is the hash of what is there now, null when nothing should be.
  Future<void> accept(SyncFile file, {String? replaces, String by = ''}) => _alone(() async {
    final from = staged(file.hash, by);
    final target = fileOf(file.path);
    if (target == null) throw const SyncStoreException(SyncStoreError.failed, 'name');
    final hash = await _digest(from.path);
    if (hash != file.hash) {
      _delete(from);
      throw const SyncStoreException(SyncStoreError.damaged);
    }
    await _expect(file.path, target, replaces);
    try {
      await fs.directory(p.dirname(target)).create(recursive: true);
      // Complete and on the same drive before anything is taken away.
      final ready = fs.file('$target.mm6part');
      await _move(from, ready);
      try {
        await ready.setLastModified(DateTime.fromMillisecondsSinceEpoch(file.modified, isUtc: true));
      } on FileSystemException {
        // Some phones do not allow it; the content decides, not the date.
      }
      if (replaces != null) await _keep(file.path, fs.file(target));
      await ready.rename(target);
    } on FileSystemException catch (e) {
      _delete(fs.file('$target.mm6part'));
      throw SyncStoreException(
        _inUse(e) ? SyncStoreError.held : SyncStoreError.failed,
        e.osError?.message ?? e.message,
      );
    }
    await _note(file.path, target, file.hash);
  });

  /// Copies a file this device has already to another name there.
  Future<bool> acceptFromOwn(SyncFile file, {String? replaces, String by = ''}) async {
    final own = _known?.values.where((f) => f.hash == file.hash && f.size == file.size).firstOrNull;
    final source = own == null ? null : fileOf(own.path);
    if (source == null) return false;
    try {
      await fs.directory(cache).create(recursive: true);
      await fs.file(source).copy(staged(file.hash, by).path);
    } on FileSystemException {
      return false;
    }
    try {
      await accept(file, replaces: replaces, by: by);
      return true;
    } on SyncStoreException catch (e) {
      // The copy it was made from has changed meanwhile: get it properly.
      if (e.error == SyncStoreError.damaged) return false;
      rethrow;
    }
  }

  /// Gives a file another name, as long as it still has the content [hash].
  Future<void> move(String path, String to, String hash) => _alone(() async {
    final from = fileOf(path);
    final target = fileOf(to);
    if (from == null || target == null) throw const SyncStoreException(SyncStoreError.failed, 'name');
    await _expect(path, from, hash);
    // `song.mm6` to `Song.mm6` is the same file here.
    if (syncKey(path) != syncKey(to)) await _expect(to, target, null);
    try {
      await fs.directory(p.dirname(target)).create(recursive: true);
      await fs.file(from).rename(target);
    } on FileSystemException catch (e) {
      throw SyncStoreException(
        _inUse(e) ? SyncStoreError.held : SyncStoreError.failed,
        e.osError?.message ?? e.message,
      );
    }
    _known?.remove(syncKey(path));
    await _note(to, target, hash);
  });

  /// Takes a file away, into the older versions.
  Future<void> remove(String path, String hash) => _alone(() async {
    final file = fileOf(path);
    if (file == null) throw const SyncStoreException(SyncStoreError.failed, 'name');
    await _expect(path, file, hash);
    try {
      await _keep(path, fs.file(file));
    } on FileSystemException catch (e) {
      throw SyncStoreException(
        _inUse(e) ? SyncStoreError.held : SyncStoreError.failed,
        e.osError?.message ?? e.message,
      );
    }
    _known?.remove(syncKey(path));
    _unsaved++;
  });

  /// Takes away a file the user deletes in the app, whatever is in it.
  Future<void> discard(String path) => _alone(() async {
    final file = fileOf(path);
    if (file == null || !await fs.file(file).exists()) return;
    try {
      await _keep(path, fs.file(file));
    } on FileSystemException catch (e) {
      throw SyncStoreException(SyncStoreError.failed, e.osError?.message ?? e.message);
    }
    _known?.remove(syncKey(path));
    _unsaved++;
  });

  /// Whether [path] had the content [hash] and this length when it was last
  /// looked at.
  bool knows(String path, String hash, int size) => switch (_known?[syncKey(path)]) {
    final f? => f.hash == hash && f.size == size,
    null => false,
  };

  /// Whether a file called [path] is there.
  bool has(String path) => switch (fileOf(path)) {
    final file? => fs.typeSync(file) != FileSystemEntityType.notFound,
    null => false,
  };

  Future<void> _expect(String path, String file, String? hash) async {
    final now = fs.file(file);
    final exists = await now.exists();
    if (hash == null) {
      if (exists || await fs.directory(file).exists()) throw const SyncStoreException(SyncStoreError.changed);
      return;
    }
    if (!exists) throw const SyncStoreException(SyncStoreError.changed);
    if (isHeld?.call(file) ?? false) throw const SyncStoreException(SyncStoreError.held);
    final stat = await now.stat();
    final k = _known?[syncKey(path)];
    final same = k != null && k.size == stat.size && k.modified == stat.modified.millisecondsSinceEpoch;
    if ((same ? k.hash : await _digest(file)) != hash) {
      throw const SyncStoreException(SyncStoreError.changed);
    }
  }

  Future<void> _note(String path, String file, String hash) async {
    final stat = await fs.file(file).stat();
    (_known ??= {})[syncKey(path)] = SyncFile(
      path: path,
      size: stat.size,
      modified: stat.modified.millisecondsSinceEpoch,
      hash: hash,
    );
    if (++_unsaved >= 100) await flush();
  }

  static bool _inUse(FileSystemException e) => Os.isWindows && const {32, 33}.contains(e.osError?.errorCode);

  static void _delete(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // It is cleared later.
    }
  }

  static Future<void> _move(File from, File to) async {
    try {
      await from.rename(to.path);
    } on FileSystemException {
      // Another drive.
      await from.copy(to.path);
      _delete(from);
    }
  }

  // ---- Older versions -------------------------------------------------------

  static String _two(int n) => '$n'.padLeft(2, '0');

  Future<void> _keep(String path, File file) async {
    final t = _now();
    final day = '${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}.${_two(t.minute)}.${_two(t.second)}';
    var folder = p.join(older, day);
    for (var n = 2; fs.file(p.joinAll([folder, ...path.split('/')])).existsSync(); n++) {
      folder = p.join(older, '$day ($n)');
    }
    final target = fs.file(p.joinAll([folder, ...path.split('/')]));
    await target.parent.create(recursive: true);
    await _move(file, target);
  }

  static final _day = RegExp(r'^(\d{4})-(\d\d)-(\d\d) (\d\d)\.(\d\d)\.(\d\d)( \(\d+\))?$');

  static DateTime? _dayOf(String folder) {
    final m = _day.firstMatch(folder);
    if (m == null) return null;
    int n(int i) => int.parse(m[i]!);
    return DateTime(n(1), n(2), n(3), n(4), n(5), n(6));
  }

  /// What is kept, the latest first.
  Future<List<OlderVersion>> olderVersions() async {
    final out = <OlderVersion>[];
    final root = fs.directory(older);
    if (!await root.exists()) return out;
    await for (final day in root.list(followLinks: false)) {
      final when = day is Directory ? _dayOf(p.basename(day.path)) : null;
      if (when == null) continue;
      await for (final f in (day as Directory).list(recursive: true, followLinks: false)) {
        if (f is! File) continue;
        final path = p.split(p.relative(f.path, from: day.path)).join('/');
        if (isSafeSyncPath(path)) out.add(OlderVersion(file: f.path, path: path, when: when, size: await f.length()));
      }
    }
    return out..sort((a, b) => b.when.compareTo(a.when));
  }

  /// Puts [v] back next to what is there now, with [label] in its name if
  /// its own is taken. Returns its path on the wire.
  Future<String> restore(OlderVersion v, String label) => _alone(() async {
    final path = has(v.path) ? besidePath(v.path, label, has) : v.path;
    final target = fileOf(path);
    if (target == null) throw const SyncStoreException(SyncStoreError.failed, 'name');
    try {
      await fs.directory(p.dirname(target)).create(recursive: true);
      await fs.file(v.file).copy(target);
      _delete(fs.file(v.file));
    } on FileSystemException catch (e) {
      throw SyncStoreException(SyncStoreError.failed, e.osError?.message ?? e.message);
    }
    return path;
  });

  /// Deletes older versions after [keepOlder], and what arrived only in part
  /// and was never asked for again.
  Future<void> tidy() async {
    final limit = _now().subtract(keepOlder);
    try {
      final root = fs.directory(older);
      if (await root.exists()) {
        await for (final d in root.list(followLinks: false)) {
          final when = d is Directory ? _dayOf(p.basename(d.path)) : null;
          if (when != null && when.isBefore(limit)) await d.delete(recursive: true);
        }
      }
      final parts = fs.directory(cache);
      if (await parts.exists()) {
        await for (final f in parts.list(followLinks: false)) {
          if (f is File && (await f.lastModified()).isBefore(_now().subtract(const Duration(days: 7)))) {
            await f.delete();
          }
        }
      }
    } on FileSystemException {
      // The next time, then.
    }
  }

  // ---- Memory ---------------------------------------------------------------

  Future<Map<String, SyncFile>> _recall() async {
    try {
      final list = jsonDecode(await fs.file(memory).readAsString()) as List;
      return {for (final f in list.map(SyncFile.fromJson).nonNulls) f.key: f};
    } on Object {
      return {}; // The first time, or damaged: everything is read again.
    }
  }

  /// Writes down what is known. Should it not come to that, the files are
  /// read once more the next time.
  Future<void> flush() async {
    if (_unsaved == 0) return;
    _unsaved = 0;
    final text = jsonEncode([for (final f in (_known ?? const <String, SyncFile>{}).values) f.toJson()]);
    await writeSafely(memory, text);
  }
}

/// Writes what arrives in pieces of a few kilobytes to [file] in large ones:
/// each write is a way to another thread and back, and one for every piece
/// would take most of the time.
class PieceWriter {
  PieceWriter(this.file);

  final RandomAccessFile file;
  static const _enough = 512 * 1024;
  final _waiting = BytesBuilder(copy: false);

  Future<void> add(List<int> piece) async {
    _waiting.add(piece);
    if (_waiting.length >= _enough) await _write();
  }

  Future<void> _write() async {
    if (_waiting.isEmpty) return;
    final bytes = _waiting.takeBytes();
    await file.writeFrom(bytes);
  }

  /// What came until now is kept, also when the rest never does: the next
  /// try goes on from there.
  Future<void> close() async {
    try {
      await _write();
    } finally {
      await file.close();
    }
  }
}

int _written = 0;

/// Writes [text] so that the file is either the old or the new one, also
/// when two do it at once. A file that cannot be written is left as it is.
Future<void> writeSafely(String path, String text) async {
  final part = fs.file('$path.${_written++}.tmp');
  try {
    await part.parent.create(recursive: true);
    await part.writeAsString(text, flush: true);
    await part.rename(path);
  } on FileSystemException {
    SyncStore._delete(part);
  }
}

class _Found {
  const _Found(this.file, this.path, this.size, this.modified);
  final String file;
  final String path;
  final int size;
  final int modified;
}

typedef _Listing = ({List<_Found> files, Set<String> unsure, Set<SyncFolder> absent});

// The functions for other isolates are made here, at the top, so that they
// carry nothing along but what they need.

_Listing Function() _lister(Map<SyncFolder, String> roots) => () {
  final files = <_Found>[];
  final unsure = <String>{};
  final absent = <SyncFolder>{};
  final seen = <String>{};
  for (final MapEntry(key: folder, value: root) in roots.entries) {
    if (!fs.directory(root).existsSync()) {
      absent.add(folder);
      continue;
    }
    void walk(Directory d, String path) {
      final List<FileSystemEntity> entries;
      try {
        entries = d.listSync(followLinks: false)..sort((a, b) => a.path.compareTo(b.path));
      } on FileSystemException {
        // What is in there is not known: the folder is left alone.
        absent.add(folder);
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        final at = '$path/$name';
        if (e is Directory) {
          if (!name.startsWith('.')) walk(e, at);
        } else if (e is File && !isIgnoredName(name)) {
          final key = syncKey(at);
          final stat = e.statSync();
          if (stat.type == FileSystemEntityType.notFound) continue;
          if (!isSafeSyncPath(at) || !seen.add(key)) {
            unsure.add(key);
          } else {
            files.add(_Found(e.path, at, stat.size, stat.modified.millisecondsSinceEpoch));
          }
        }
      }
    }

    walk(fs.directory(root), folder.wire);
  }
  return (files: files, unsure: unsure, absent: absent);
};

List<String?> Function() _hasher(List<_Found> files) =>
    () => [
      for (final f in files)
        () {
          final hash = _hashFile(f.file);
          final after = fs.file(f.file).statSync();
          // Written to while it was read: the next time.
          return after.size == f.size && after.modified.millisecondsSinceEpoch == f.modified ? hash : null;
        }(),
    ];

/// A small file is read before another isolate would have started.
Future<String?> _digest(String file) async {
  final stat = await fs.file(file).stat();
  return stat.size < 256 * 1024 ? _hashFile(file) : inBackground(_hashOf(file));
}

String? Function() _hashOf(String file) =>
    () => _hashFile(file);

String? _hashFile(String file) {
  RandomAccessFile? f;
  try {
    f = fs.file(file).openSync();
    late final Digest digest;
    final sink = sha256.startChunkedConversion(ChunkedConversionSink.withCallback((all) => digest = all.single));
    final buffer = Uint8List(256 * 1024);
    for (var n = f.readIntoSync(buffer); n > 0; n = f.readIntoSync(buffer)) {
      sink.addSlice(buffer, 0, n, false);
    }
    sink.close();
    return '$digest';
  } on FileSystemException {
    return null;
  } finally {
    f?.closeSync();
  }
}
