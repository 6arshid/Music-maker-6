import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/app_dirs.dart';
import 'phone_link.dart';

/// Audio formats the engine decodes.
const audioExtensions = ['wav', 'flac', 'mp3', 'ogg', 'oga', 'm4a', 'mp4', 'aac', 'aif', 'aiff'];
const soundFontExtensions = ['sf2'];
const projectExtensions = ['mm6'];
const midiExtensions = ['mid', 'midi'];

/// Projects of other programs: FL Studio (and Mobile), REAPER, Ableton
/// Live, LMMS, and DAWproject, which Cubase, Studio One and Bitwig write.
const foreignExtensions = ['flp', 'flm', 'rpp', 'als', 'mmp', 'mmpz', 'dawproject'];

/// Projects that only their own program can read. They can be picked, to be
/// told how to bring the song over.
const closedExtensions = ['cpr', 'band', 'logicx', 'logic', 'ptx', 'ptf', 'song'];

/// FL Studio presets and scores, which are added to the open project.
const presetExtensions = ['fst'];
const scoreExtensions = ['fsc'];

/// All that File › Open takes: projects of any program, also in a ZIP file,
/// and what is added to the open one.
const openableExtensions = [
  ...projectExtensions,
  ...foreignExtensions,
  'zip',
  ...presetExtensions,
  ...scoreExtensions,
  ...midiExtensions,
  ...closedExtensions,
];

/// Plugin files, and what they come in.
const pluginExtensions = ['clap', 'vst3', 'dll', 'zip'];

/// Programs that install plugins.
const installerExtensions = ['exe', 'msi'];

/// Whether [path] ends in one of [extensions] (any case).
bool hasExtension(String path, List<String> extensions) {
  final ext = p.extension(path).toLowerCase();
  return ext.length > 1 && extensions.contains(ext.substring(1));
}

/// What a file dialog lists: a name for its file-type menu and the
/// extensions, without dots (the first one is the default for saving).
@immutable
class FileKind {
  const FileKind(this.label, this.extensions);

  final String label;
  final List<String> extensions;

  /// No extensions = files of any kind.
  XTypeGroup get _group => XTypeGroup(label: label, extensions: extensions.isEmpty ? null : extensions);
}

/// Native file dialogs. Providers, so tests can substitute them; each
/// resolves to null when cancelled.
typedef OpenFileDialog = Future<String?> Function(FileKind kind, {String? initialDirectory});
typedef OpenFilesDialog = Future<List<String>> Function(FileKind kind, {String? initialDirectory});
typedef SaveFileDialog = Future<String?> Function(FileKind kind, {String? initialDirectory, String? suggestedName});
typedef FolderDialog = Future<String?> Function({String? initialDirectory});

/// A folder the dialog can start in, or null.
String? _existing(String? dir) => dir != null && dir.isNotEmpty && Directory(dir).existsSync() ? dir : null;

final openFileDialogProvider = Provider<OpenFileDialog>(
  (ref) =>
      (kind, {initialDirectory}) async =>
          (await openFile(acceptedTypeGroups: [kind._group], initialDirectory: _existing(initialDirectory)))?.path,
);

/// Several files at once; empty when cancelled.
final openFilesDialogProvider = Provider<OpenFilesDialog>(
  (ref) =>
      (kind, {initialDirectory}) async => [
        for (final f in await openFiles(
          acceptedTypeGroups: [kind._group],
          initialDirectory: _existing(initialDirectory),
        ))
          f.path,
      ],
);

/// Asks where to save; nothing is written. The returned path may lack the
/// extension: see [withExtension].
final saveFileDialogProvider = Provider<SaveFileDialog>(
  (ref) => (kind, {initialDirectory, suggestedName}) async {
    // Phones have no such dialog: the file goes into the app's folder,
    // next to what is there.
    if (onMobile) return _besideOthers(initialDirectory ?? ref.read(appDirsProvider).exports, suggestedName, kind);
    final picked = await getSaveLocation(
      acceptedTypeGroups: [kind._group],
      initialDirectory: _existing(initialDirectory),
      suggestedName: suggestedName,
    );
    return picked?.path;
  },
);

String _besideOthers(String folder, String? name, FileKind kind) {
  Directory(folder).createSync(recursive: true);
  final base = p.basenameWithoutExtension(name ?? kind.label);
  final end = name == null ? '.${kind.extensions.first}' : p.extension(name);
  for (var n = 1; ; n++) {
    final path = p.join(folder, '$base${n == 1 ? '' : ' $n'}$end');
    if (!File(path).existsSync()) return path;
  }
}

final folderDialogProvider = Provider<FolderDialog>(
  (ref) =>
      ({initialDirectory}) => getDirectoryPath(initialDirectory: _existing(initialDirectory)),
);

/// [path] with the first of [extensions] added, unless it already ends in
/// one of them (any case).
String withExtension(String path, List<String> extensions) {
  if (hasExtension(path, extensions)) return path;
  return '$path.${extensions.first}';
}

/// [name] made safe as a file name on every system ('' when nothing is left).
String safeFileName(String name) =>
    name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
