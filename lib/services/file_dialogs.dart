import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Audio formats the engine decodes.
const audioExtensions = ['wav', 'flac', 'mp3', 'ogg', 'oga', 'm4a', 'mp4', 'aac', 'aif', 'aiff'];
const soundFontExtensions = ['sf2'];
const projectExtensions = ['mm6'];
const midiExtensions = ['mid', 'midi'];

/// Projects of other programs: FL Studio, REAPER, Ableton Live, LMMS.
const foreignExtensions = ['flp', 'rpp', 'als', 'mmp', 'mmpz'];

/// Plugin files, and what they come in.
const pluginExtensions = ['clap', 'vst3', 'dll', 'zip'];

/// Programs that install plugins.
const installerExtensions = ['exe', 'msi'];

/// What a file dialog lists: a name for its file-type menu and the
/// extensions, without dots (the first one is the default for saving).
@immutable
class FileKind {
  const FileKind(this.label, this.extensions);

  final String label;
  final List<String> extensions;

  XTypeGroup get _group => XTypeGroup(label: label, extensions: extensions);
}

/// Native file dialogs. Providers, so tests can substitute them; each
/// resolves to null when cancelled.
typedef OpenFileDialog = Future<String?> Function(FileKind kind, {String? initialDirectory});
typedef SaveFileDialog = Future<String?> Function(FileKind kind, {String? initialDirectory, String? suggestedName});
typedef FolderDialog = Future<String?> Function({String? initialDirectory});

/// A folder the dialog can start in, or null.
String? _existing(String? dir) => dir != null && dir.isNotEmpty && Directory(dir).existsSync() ? dir : null;

final openFileDialogProvider = Provider<OpenFileDialog>(
  (ref) =>
      (kind, {initialDirectory}) async =>
          (await openFile(acceptedTypeGroups: [kind._group], initialDirectory: _existing(initialDirectory)))?.path,
);

/// Asks where to save; nothing is written. The returned path may lack the
/// extension: see [withExtension].
final saveFileDialogProvider = Provider<SaveFileDialog>(
  (ref) =>
      (kind, {initialDirectory, suggestedName}) async => (await getSaveLocation(
        acceptedTypeGroups: [kind._group],
        initialDirectory: _existing(initialDirectory),
        suggestedName: suggestedName,
      ))?.path,
);

final folderDialogProvider = Provider<FolderDialog>(
  (ref) =>
      ({initialDirectory}) => getDirectoryPath(initialDirectory: _existing(initialDirectory)),
);

/// [path] with the first of [extensions] added, unless it already ends in
/// one of them (any case).
String withExtension(String path, List<String> extensions) {
  final ext = p.extension(path).toLowerCase();
  if (ext.length > 1 && extensions.contains(ext.substring(1))) return path;
  return '$path.${extensions.first}';
}

/// [name] made safe as a file name on every system ('' when nothing is left).
String safeFileName(String name) =>
    name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').trim().replaceAll(RegExp(r'[. ]+$'), '');
