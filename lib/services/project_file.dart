import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/background.dart';
import '../core/fs.dart';
import '../core/os.dart';
import '../model/media.dart';
import '../model/project.dart';
import '../model/song_settings.dart';
import 'zip_streams.dart';

export '../model/song_settings.dart';

/// Project files: a `.mm6` is a zip archive with `project.json` (the
/// project, its song settings and a table of embedded files) and every
/// file the project plays, stored as is under `audio/` and `soundfonts/`.
const String projectExtension = 'mm6';
const String projectFormat = 'music-maker-6';
const int projectFormatVersion = 1;
const String projectEntry = 'project.json';

enum ProjectFileError {
  /// The file does not exist.
  notFound,

  /// Not a zip archive, or a damaged one.
  unreadable,

  /// A zip, but not a Edner records 6 project.
  notAProject,

  /// Saved by a later version with a format this one cannot read.
  newerVersion,

  /// The archive could not be written (permissions, disk full, ...).
  writeFailed,
}

class ProjectFileException implements Exception {
  const ProjectFileException(this.error, [this.detail]);
  final ProjectFileError error;
  final String? detail;

  @override
  String toString() => 'ProjectFileException(${error.name}${detail == null ? '' : ': $detail'})';
}

@immutable
class SavedProject {
  const SavedProject({required this.embedded, required this.missing, this.silentPlugins = const []});

  /// Files copied into the archive.
  final int embedded;

  /// Files the project uses that were not found (kept as references).
  final List<String> missing;

  /// Plugins that did not say what their settings are: the file has those
  /// from before.
  final List<String> silentPlugins;
}

@immutable
class OpenedProject {
  const OpenedProject({required this.project, required this.song, required this.missing, required this.app});

  /// With every embedded file pointing at its extracted copy.
  final Project project;
  final SongSettings song;

  /// Files the project uses that are neither in the archive nor on disk.
  final List<String> missing;

  /// The app version that saved it ('' when unknown).
  final String app;
}

/// Writes [project] to [path] as a `.mm6` archive with every file it plays.
/// The archive is written next to [path] and moved over it when complete,
/// so a failed save leaves the previous version intact. Runs off the UI
/// isolate.
Future<SavedProject> saveProjectFile(String path, Project project, SongSettings song, {String app = ''}) =>
    inBackground(() => saveProjectFileSync(path, project, song, app: app));

/// Reads a `.mm6` archive, extracting embedded files into [mediaDir] (one
/// folder per file content, shared between projects and reused on the
/// next open). Runs off the UI isolate.
Future<OpenedProject> openProjectFile(String path, {required String mediaDir}) =>
    inBackground(() => openProjectFileSync(path, mediaDir: mediaDir));

@visibleForTesting
SavedProject saveProjectFileSync(String path, Project project, SongSettings song, {String app = ''}) {
  final files = project.mediaFiles;
  final names = <String, String>{};
  final taken = <String>{};
  final missing = <String>[];
  for (final e in files.entries) {
    if (!fs.file(e.key).existsSync()) {
      missing.add(e.key);
      continue;
    }
    final folder = switch (e.value) {
      MediaKind.soundFont => 'soundfonts',
      MediaKind.ampModel => 'models',
      MediaKind.sample => 'audio',
    };
    names[e.key] = _uniqueName(folder, p.basename(e.key), taken);
  }
  final stored = project.mapMedia(
    sample: (id) {
      if (!id.startsWith(fileScheme)) return null;
      final name = names[id.substring(fileScheme.length)];
      return name == null ? null : '$mediaScheme$name';
    },
    font: (path) => names[path] == null ? null : '$mediaScheme${names[path]}',
  );
  final doc = {
    'format': projectFormat,
    'version': projectFormatVersion,
    'app': app,
    'saved': DateTime.now().toUtc().toIso8601String(),
    'song': song.toJson(),
    'media': [
      for (final e in names.entries) {'name': e.value, 'original': e.key, 'kind': files[e.key]!.name},
    ],
    'project': stored.toJson(),
  };

  final dir = fs.directory(p.dirname(path));
  final tmp = fs.file('$path.saving');
  final enc = ZipFileEncoder();
  try {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final json = ArchiveFile.string(projectEntry, const JsonEncoder.withIndent(' ').convert(doc))
      ..compression = CompressionType.deflate
      ..compressionLevel = 6;
    if (onWeb) {
      writeZipInMemory(tmp.path, names, [json]);
    } else {
      enc.create(tmp.path, level: ZipFileEncoder.store);
      enc.addArchiveFile(json);
      for (final e in names.entries) {
        enc.addFileSync(fs.file(e.key), e.value, ZipFileEncoder.store);
      }
      enc.closeSync();
    }
    tmp.renameSync(path);
  } on Object catch (e) {
    try {
      if (!onWeb) enc.closeSync();
    } on Object {
      // Already closed or never opened.
    }
    if (tmp.existsSync()) {
      try {
        tmp.deleteSync();
      } on FileSystemException {
        // Best effort.
      }
    }
    throw ProjectFileException(ProjectFileError.writeFailed, '$e');
  }
  return SavedProject(embedded: names.length, missing: missing);
}

@visibleForTesting
OpenedProject openProjectFileSync(String path, {required String mediaDir}) {
  if (!fs.file(path).existsSync()) throw const ProjectFileException(ProjectFileError.notFound);
  final input = zipInput(path);
  try {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeStream(input);
    } on Object catch (e) {
      throw ProjectFileException(ProjectFileError.unreadable, '$e');
    }
    // The decoder reads anything without a zip directory as an empty archive.
    if (archive.isEmpty) throw const ProjectFileException(ProjectFileError.unreadable);
    final entry = archive.findFile(projectEntry);
    if (entry == null) throw const ProjectFileException(ProjectFileError.notAProject);
    final Map<String, Object?> doc;
    try {
      doc = (jsonDecode(utf8.decode(entry.content)) as Map).cast<String, Object?>();
    } on Object catch (e) {
      throw ProjectFileException(ProjectFileError.unreadable, '$e');
    }
    if (doc['format'] != projectFormat || doc['project'] is! Map) {
      throw const ProjectFileException(ProjectFileError.notAProject);
    }
    final version = (doc['version'] as num?)?.toInt() ?? 1;
    if (version > projectFormatVersion) {
      throw ProjectFileException(ProjectFileError.newerVersion, '$version');
    }

    // Extract embedded files (content-addressed, so reopening is instant).
    final extracted = <String, String>{};
    final originals = <String, String>{};
    for (final m in (doc['media'] as List? ?? const []).whereType<Map<Object?, Object?>>()) {
      final name = m['name'];
      if (name is! String) continue;
      final original = m['original'];
      if (original is String) originals[name] = original;
      final file = archive.findFile(name);
      if (file == null || !file.isFile) continue;
      // Each file gets its own folder, so the original name can come back.
      final target = extractMedia(file, mediaDir, original is String ? _baseName(original) : null);
      if (target != null) extracted[name] = target;
    }

    final Project raw;
    try {
      raw = Project.fromJson((doc['project']! as Map).cast<String, Object?>());
    } on Object catch (e) {
      throw ProjectFileException(ProjectFileError.unreadable, '$e');
    }
    String resolve(String name) => extracted[name] ?? originals[name] ?? name;
    final project = raw.mapMedia(
      sample: (id) => id.startsWith(mediaScheme) ? '$fileScheme${resolve(id.substring(mediaScheme.length))}' : null,
      font: (path) => path.startsWith(mediaScheme) ? resolve(path.substring(mediaScheme.length)) : null,
    );
    final missing = [
      for (final f in project.mediaFiles.keys)
        if (!fs.file(f).existsSync()) f,
    ]..sort();
    return OpenedProject(
      project: project,
      song: SongSettings.fromJson(doc['song']),
      missing: missing,
      app: doc['app'] as String? ?? '',
    );
  } finally {
    input.closeSync();
  }
}

/// Writes [file] to `<mediaDir>/<crc32>-<size>/<name>` unless a complete
/// copy is already there; returns its path, or null if it cannot be written.
String? extractMedia(ArchiveFile file, String mediaDir, String? name) {
  final crc = (file.crc32 ?? 0).toRadixString(16).padLeft(8, '0');
  final folder = p.join(mediaDir, '$crc-${file.size}');
  final target = p.join(folder, _safeFileName(name ?? p.posix.basename(file.name)));
  final out = fs.file(target);
  if (out.existsSync() && out.lengthSync() == file.size) return target;
  try {
    fs.directory(folder).createSync(recursive: true);
    final part = '$target.part';
    final stream = zipOutput(part);
    try {
      file.writeContent(stream);
    } finally {
      stream.closeSync();
    }
    final written = fs.file(part);
    if (out.existsSync()) out.deleteSync();
    written.renameSync(target);
    return target;
  } on Object {
    return null;
  }
}

/// `audio/kick.wav`, then `audio/kick (2).wav` for a different file with
/// the same name.
String _uniqueName(String dir, String base, Set<String> taken) {
  final safe = _safeFileName(base);
  final ext = p.extension(safe);
  final stem = p.basenameWithoutExtension(safe);
  var name = '$dir/$safe';
  for (var n = 2; taken.contains(name.toLowerCase()); n++) {
    name = '$dir/$stem ($n)$ext';
  }
  taken.add(name.toLowerCase());
  return name;
}

/// Last part of a path saved on any system (Windows or POSIX separators).
String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

String _safeFileName(String name) {
  final s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim();
  return s.isEmpty || s == '.' || s == '..' ? 'file' : s;
}
