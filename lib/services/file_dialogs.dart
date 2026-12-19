import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/app_dirs.dart';
import '../core/fs.dart';
import '../core/os.dart';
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
String? _existing(String? dir) => dir != null && dir.isNotEmpty && fs.directory(dir).existsSync() ? dir : null;

final openFileDialogProvider = Provider<OpenFileDialog>((ref) {
  return (kind, {initialDirectory}) async {
    final picked = await openFile(acceptedTypeGroups: [kind._group], initialDirectory: _existing(initialDirectory));
    if (picked == null) return null;
    return onWeb ? _upload(picked, ref.read(appDirsProvider).uploads, kind) : picked.path;
  };
});

/// Several files at once; empty when cancelled.
final openFilesDialogProvider = Provider<OpenFilesDialog>((ref) {
  return (kind, {initialDirectory}) async {
    final picked = await openFiles(acceptedTypeGroups: [kind._group], initialDirectory: _existing(initialDirectory));
    if (!onWeb) return [for (final f in picked) f.path];
    final folder = ref.read(appDirsProvider).uploads;
    return [for (final f in picked) await _upload(f, folder, kind)];
  };
});

/// A web page only gets the bytes of a picked file: they are copied into
/// the app's own storage, and the copy is what the app opens. The same file
/// picked again (same name and size) is the copy made before.
Future<String> _upload(XFile file, String folder, FileKind kind) async {
  final bytes = await file.readAsBytes();
  final same = fs.file(p.join(folder, safeFileName(file.name)));
  if (same.existsSync() && same.lengthSync() == bytes.length) return same.path;
  final path = _besideOthers(folder, safeFileName(file.name), kind);
  await fs.file(path).writeAsBytes(bytes, flush: true);
  return path;
}

/// Asks where to save; nothing is written. The returned path may lack the
/// extension: see [withExtension].
final saveFileDialogProvider = Provider<SaveFileDialog>(
  (ref) => (kind, {initialDirectory, suggestedName}) async {
    // Phones and web pages have no such dialog: the file goes into the
    // app's folder, next to what is there (a web page offers it as a
    // download afterwards).
    if (onMobile || onWeb) {
      return _besideOthers(initialDirectory ?? ref.read(appDirsProvider).exports, suggestedName, kind);
    }
    final picked = await getSaveLocation(
      acceptedTypeGroups: [kind._group],
      initialDirectory: _existing(initialDirectory),
      suggestedName: suggestedName,
    );
    return picked?.path;
  },
);

String _besideOthers(String folder, String? name, FileKind kind) {
  fs.directory(folder).createSync(recursive: true);
  final base = p.basenameWithoutExtension(name ?? kind.label);
  final end = name == null ? '.${kind.extensions.first}' : p.extension(name);
  for (var n = 1; ; n++) {
    final path = p.join(folder, '$base${n == 1 ? '' : ' $n'}$end');
    if (!fs.file(path).existsSync()) return path;
  }
}

/// A web page cannot be given a folder: null there.
final folderDialogProvider = Provider<FolderDialog>(
  (ref) =>
      ({initialDirectory}) async => onWeb ? null : getDirectoryPath(initialDirectory: _existing(initialDirectory)),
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
