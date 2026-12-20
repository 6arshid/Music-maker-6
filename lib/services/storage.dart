import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/background.dart';
import '../core/fs.dart';
import '../model/media.dart';
import '../model/project.dart';
import 'project_file.dart';
import 'zip_streams.dart';

/// Files the app keeps that may no longer be needed, and who needs them.
///
/// - `Media`: sounds taken out of opened project files. Every project file
///   has its own copy, so they come back when it is opened again.
/// - `Narration`: takes made by the speech service. They cannot be made
///   again just like that.
///
/// Recordings, projects and exports are the user's own and not touched here.
@immutable
class StorageQuery {
  const StorageQuery({
    required this.media,
    required this.narration,
    required this.autosave,
    this.versions,
    this.ownSession,
    this.used = const {},
    this.keepWithin = const [],
    this.projects = const [],
    this.projectFolders = const [],
  });

  /// Folders.
  final String media;
  final String narration;
  final String autosave;

  /// The versions of projects: the sounds they refer to stay.
  final String? versions;

  /// This app's autosave session: its lock does not mean another app runs.
  final String? ownSession;

  /// Files in use by the open project, its undo steps and the clipboard.
  final Set<String> used;

  /// Files and folders to keep with everything in them (favourites).
  final List<String> keepWithin;

  /// Known project files, and folders that hold some.
  final List<String> projects;
  final List<String> projectFolders;
}

@immutable
class StoredFile {
  const StoredFile(this.path, this.size);
  final String path;
  final int size;
}

@immutable
class StorageReport {
  const StorageReport({
    this.mediaSize = 0,
    this.unusedMedia = const [],
    this.narrationSize = 0,
    this.unusedTakes = const [],
    this.otherSession = false,
    this.unreadable = const [],
  });

  /// All the files there, used or not (bytes).
  final int mediaSize;
  final int narrationSize;
  final List<StoredFile> unusedMedia;
  final List<StoredFile> unusedTakes;

  /// Another copy of the app runs. What it uses is not known, so nothing
  /// counts as unused.
  final bool otherSession;

  /// Projects that could not be looked into: until then, every take may be
  /// one of theirs.
  final List<String> unreadable;

  static int sizeOf(List<StoredFile> files) => files.fold(0, (n, f) => n + f.size);
}

Future<StorageReport> measureStorage(StorageQuery q) => inBackground(() => measureStorageSync(q));

@visibleForTesting
StorageReport measureStorageSync(StorageQuery q) {
  final media = _filesIn(q.media);
  final takes = _filesIn(q.narration);
  final mediaSize = StorageReport.sizeOf(media);
  final narrationSize = StorageReport.sizeOf(takes);
  if (_otherSession(q.autosave, q.ownSession)) {
    return StorageReport(mediaSize: mediaSize, narrationSize: narrationSize, otherSession: true);
  }

  final used = {for (final f in q.used) p.canonicalize(f)};
  final unreadable = <String>[];
  for (final f in _filesIn(q.autosave, deep: false)) {
    if (!RegExp(r'^autosave-.+\.json$').hasMatch(p.basename(f.path))) continue;
    try {
      final doc = jsonDecode(fs.file(f.path).readAsStringSync()) as Map;
      used.addAll(_filesOf(doc['project'] as Map));
    } on Object {
      unreadable.add(f.path);
    }
  }
  if (q.versions case final dir?) {
    for (final f in _filesIn(dir)) {
      if (p.extension(f.path) != '.json') continue;
      try {
        final doc = jsonDecode(fs.file(f.path).readAsStringSync()) as Map;
        used.addAll(_filesOf(doc['project'] as Map));
      } on Object {
        unreadable.add(f.path);
      }
    }
  }
  // An autosave has no copies of its sounds: if one cannot be read, every
  // file may be needed.
  if (unreadable.isNotEmpty) {
    return StorageReport(mediaSize: mediaSize, narrationSize: narrationSize, unreadable: unreadable);
  }

  final keep = [for (final k in q.keepWithin) p.canonicalize(k)];
  bool free(StoredFile f) {
    final path = p.canonicalize(f.path);
    return !used.contains(path) && !keep.any((k) => k == path || p.isWithin(k, path));
  }

  final unusedMedia = media.where(free).toList();
  // Takes: the projects that are saved keep theirs, although each has a copy.
  final projects = {
    for (final f in q.projects) p.canonicalize(f): f,
    for (final d in q.projectFolders)
      for (final f in _filesIn(d))
        if (p.extension(f.path).toLowerCase() == '.$projectExtension') p.canonicalize(f.path): f.path,
  };
  if (takes.isNotEmpty) {
    for (final f in projects.values) {
      if (!fs.file(f).existsSync()) continue;
      try {
        used.addAll(_filesOfProject(f));
      } on Object {
        unreadable.add(f);
      }
    }
  }
  final fresh = DateTime.now().subtract(const Duration(minutes: 5));
  final unusedTakes = [
    if (unreadable.isEmpty)
      for (final f in takes)
        // Only what the app named itself; and a take that was just written
        // may be on its way into the project.
        if (_take.hasMatch(p.basename(f.path)) && fs.file(f.path).lastModifiedSync().isBefore(fresh) && free(f)) f,
  ];
  return StorageReport(
    mediaSize: mediaSize,
    unusedMedia: List.unmodifiable(unusedMedia),
    narrationSize: narrationSize,
    unusedTakes: List.unmodifiable(unusedTakes),
    unreadable: List.unmodifiable(unreadable),
  );
}

final _take = RegExp(r'^take-\d{8}-\d{6}-\d+(-\d+)?\.wav(\.part)?$');

/// Deletes [files] that lie in [folder], and the folders this empties.
/// Returns how many bytes that freed; a file in use stays.
Future<int> deleteStored(List<StoredFile> files, String folder) => inBackground(() {
  var freed = 0;
  for (final f in files) {
    if (!p.isWithin(p.canonicalize(folder), p.canonicalize(f.path))) continue;
    try {
      fs.file(f.path).deleteSync();
      freed += f.size;
      final parent = fs.directory(p.dirname(f.path));
      if (!p.equals(parent.path, folder) && parent.listSync().isEmpty) parent.deleteSync();
    } on FileSystemException {
      // In use, or gone already.
    }
  }
  return freed;
});

/// The files in [dir] and the folders in it. Links are not followed: what
/// they point to is not ours.
List<StoredFile> _filesIn(String dir, {bool deep = true}) {
  final out = <StoredFile>[];
  void walk(Directory d) {
    final List<FileSystemEntity> entries;
    try {
      entries = d.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      if (e is Directory && deep) walk(e);
      if (e is! File) continue;
      try {
        out.add(StoredFile(e.path, e.lengthSync()));
      } on FileSystemException {
        // Gone meanwhile.
      }
    }
  }

  final root = fs.directory(dir);
  if (root.existsSync()) walk(root);
  return out;
}

/// Whether another running app holds its session lock in [dir] (see
/// AutosaveController).
bool _otherSession(String dir, String? own) {
  for (final f in _filesIn(dir, deep: false)) {
    final id = RegExp(r'^session-(.+)\.lock$').firstMatch(p.basename(f.path))?.group(1);
    if (id == null || id == own) continue;
    RandomAccessFile? lock;
    try {
      lock = fs.file(f.path).openSync(mode: FileMode.append);
      lock.lockSync(FileLock.exclusive, 0, 1);
      lock.unlockSync(0, 1);
    } on FileSystemException {
      return true;
    } finally {
      try {
        lock?.closeSync();
      } on FileSystemException {
        // Already closed.
      }
    }
  }
  return false;
}

Iterable<String> _filesOf(Map<Object?, Object?> project) =>
    Project.fromJson(project.cast<String, Object?>()).mediaFiles.keys.map(p.canonicalize);

/// The files a project was saved with: where its copies came from, and what
/// it only refers to.
Set<String> _filesOfProject(String path) {
  final input = zipInput(path);
  try {
    final entry = ZipDecoder().decodeStream(input).findFile(projectEntry);
    if (entry == null) throw const ProjectFileException(ProjectFileError.notAProject);
    final doc = (jsonDecode(utf8.decode(entry.content)) as Map).cast<String, Object?>();
    return {
      for (final m in (doc['media'] as List? ?? const []).whereType<Map<Object?, Object?>>())
        if (m['original'] case final String original) p.canonicalize(original),
      ..._filesOf(doc['project']! as Map),
    };
  } finally {
    input.closeSync();
  }
}
