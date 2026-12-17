import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/app_dirs.dart';
import '../../core/settings/app_settings.dart';
import '../../model/project.dart';
import '../../model/project_notifier.dart';
import '../../model/song_settings.dart';
import '../plugins/plugin_state.dart';
import '../transport/transport_state.dart';
import 'document.dart';

const String autosaveFormat = 'music-maker-6-autosave';
const int autosaveFormatVersion = 1;

/// Unsaved work left behind by a session that did not exit cleanly.
@immutable
class LeftWork {
  const LeftWork({required this.file, required this.lockFile, required this.savedAt, this.projectPath});

  /// The autosave (`autosave-<session>.json`).
  final String file;
  final String lockFile;
  final DateTime savedAt;

  /// The project file it belongs to; null when it was never saved.
  final String? projectPath;
}

/// Recovered work, ready to load.
typedef RecoveredWork = ({Project project, SongSettings song, String? path});

/// Autosave and crash recovery.
///
/// Every running app holds `session-<id>.lock` in the autosave folder,
/// locked for as long as it runs, and keeps its unsaved work in
/// `autosave-<id>.json` (absolute file references, nothing embedded). A
/// clean exit removes both. An autosave whose session lock is free, or
/// gone, was left by an app that crashed or was killed: [start] finds it
/// so it can be offered back.
class AutosaveController {
  AutosaveController(this.ref);

  final Ref ref;
  final List<ProviderSubscription<Object?>> _subs = [];
  Timer? _timer;
  RandomAccessFile? _lock;
  String? _id;
  bool _writing = false;

  /// What the autosave file holds (null = no file).
  ({int top, int generation, int plugins, SongSettings song})? _written;

  String get _dir => ref.read(appDirsProvider).autosave;

  /// This session's autosave file; null before [start].
  String? get file => _id == null ? null : p.join(_dir, 'autosave-$_id.json');

  bool get started => _id != null;

  /// Names this session's files; null before [start].
  String? get session => _id;

  /// Claims a session, starts the timer and returns work left by sessions
  /// that ended without a clean exit, newest first.
  Future<List<LeftWork>> start() async {
    if (_id != null) return const [];
    final dir = _dir;
    try {
      Directory(dir).createSync(recursive: true);
    } on FileSystemException {
      return const [];
    }
    final left = await _findLeftWork(dir);
    final id = '$pid-${DateTime.now().millisecondsSinceEpoch}';
    try {
      final lock = File(p.join(dir, 'session-$id.lock')).openSync(mode: FileMode.write);
      lock.writeStringSync('$pid');
      lock.lockSync(FileLock.exclusive, 0, 1);
      _lock = lock;
      _id = id;
    } on FileSystemException {
      return left;
    }
    _subs.add(ref.listen<int>(settingsProvider.select((s) => s.autosaveMinutes), (_, m) => _schedule(m)));
    _subs.add(
      ref.listen<bool>(documentProvider.select((d) => d.dirty), (_, dirty) {
        if (!dirty) _deleteFile();
      }),
    );
    _schedule(ref.read(settingsProvider).autosaveMinutes);
    return left;
  }

  void _schedule(int minutes) {
    _timer?.cancel();
    _timer = minutes <= 0 ? null : Timer.periodic(Duration(minutes: minutes), (_) => tick());
  }

  /// Writes the autosave when there is unsaved work it does not hold yet;
  /// removes it when there is none.
  Future<void> tick() async {
    final target = file;
    if (target == null || _writing) return;
    final doc = ref.read(documentProvider);
    if (!doc.dirty) {
      _deleteFile();
      return;
    }
    if (doc.busy) return;
    final pn = ref.read(projectProvider.notifier);
    final song = ref.read(transportProvider.notifier).song;
    final key = (top: pn.history.topId, generation: pn.generation, plugins: ref.read(pluginEditsProvider), song: song);
    if (key == _written) return;
    final header = <String, Object?>{
      'format': autosaveFormat,
      'version': autosaveFormatVersion,
      'path': doc.path,
      'saved': DateTime.now().toUtc().toIso8601String(),
      'song': song.toJson(),
    };
    _writing = true;
    try {
      final now = await withPluginSettings(ref, ref.read(projectProvider));
      await _write(target, header, now.project);
      _written = key;
    } on Object {
      // A full disk or a locked file: the next tick tries again.
    } finally {
      _writing = false;
    }
    // Saved while this was being written: the autosave is stale.
    if (!ref.read(documentProvider).dirty) _deleteFile();
  }

  void _deleteFile() {
    final f = file;
    if (f == null || _writing) return;
    _written = null;
    _tryDelete(f);
  }

  /// Clean exit: removes the autosave and the session lock.
  void shutdown() {
    _timer?.cancel();
    _timer = null;
    final f = file;
    final lock = _lock;
    final id = _id;
    _id = null;
    _lock = null;
    if (f != null) _tryDelete(f);
    if (lock != null) {
      try {
        lock.unlockSync(0, 1);
        lock.closeSync();
      } on FileSystemException {
        // Closing the process releases it anyway.
      }
      if (id != null) _tryDelete(p.join(_dir, 'session-$id.lock'));
    }
  }

  void dispose() {
    _timer?.cancel();
    for (final s in _subs) {
      s.close();
    }
  }

  /// Reads left work. Throws when the file cannot be read.
  static Future<RecoveredWork> read(LeftWork w) => Isolate.run(() {
    final doc = (jsonDecode(File(w.file).readAsStringSync()) as Map).cast<String, Object?>();
    return (
      project: Project.fromJson((doc['project']! as Map).cast<String, Object?>()),
      song: SongSettings.fromJson(doc['song']),
      path: doc['path'] as String?,
    );
  });

  /// Removes left work (recovered or discarded).
  static void forget(LeftWork w) {
    _tryDelete(w.file);
    _tryDelete(w.lockFile);
  }

  static Future<void> _write(String target, Map<String, Object?> header, Project project) => Isolate.run(() {
    final tmp = File('$target.tmp');
    tmp.writeAsStringSync(jsonEncode({...header, 'project': project.toJson()}), flush: true);
    tmp.renameSync(target);
  });

  static Future<List<LeftWork>> _findLeftWork(String dir) async {
    final autosaves = <String, File>{};
    final locks = <String, File>{};
    try {
      for (final e in Directory(dir).listSync()) {
        if (e is! File) continue;
        final name = p.basename(e.path);
        if (RegExp(r'^autosave-(.+)\.json$').firstMatch(name) case final m?) autosaves[m.group(1)!] = e;
        if (RegExp(r'^session-(.+)\.lock$').firstMatch(name) case final m?) locks[m.group(1)!] = e;
      }
    } on FileSystemException {
      return const [];
    }
    final left = <LeftWork>[];
    for (final MapEntry(key: id, value: lock) in locks.entries) {
      if (_heldByAnother(lock)) {
        autosaves.remove(id);
      } else if (!autosaves.containsKey(id)) {
        _tryDelete(lock.path);
      }
    }
    for (final MapEntry(key: id, value: f) in autosaves.entries) {
      final header = await _readHeader(f.path);
      if (header == null) {
        _tryDelete(f.path);
        continue;
      }
      left.add(
        LeftWork(
          file: f.path,
          lockFile: p.join(dir, 'session-$id.lock'),
          savedAt: header.saved ?? f.lastModifiedSync(),
          projectPath: header.path,
        ),
      );
    }
    left.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return left;
  }

  /// Format check plus the project path and time; null when unusable.
  static Future<({String? path, DateTime? saved})?> _readHeader(String path) => Isolate.run(() {
    try {
      final doc = jsonDecode(File(path).readAsStringSync());
      if (doc is! Map || doc['format'] != autosaveFormat || doc['project'] is! Map) return null;
      final saved = doc['saved'];
      return (path: doc['path'] as String?, saved: saved is String ? DateTime.tryParse(saved)?.toLocal() : null);
    } on Object {
      return null;
    }
  });

  /// Whether a running app holds [lock].
  static bool _heldByAnother(File lock) {
    RandomAccessFile? f;
    try {
      f = lock.openSync(mode: FileMode.append);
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

  static void _tryDelete(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } on FileSystemException {
      // In use or gone: the next start sorts it out.
    }
  }
}

final autosaveProvider = Provider<AutosaveController>((ref) {
  final c = AutosaveController(ref);
  ref.onDispose(c.dispose);
  return c;
});
