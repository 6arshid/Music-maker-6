/// The app's earlier name. Up to version 1.0.x it was called "Music Maker 6",
/// and its folders carried that name. At the first start under the new name
/// the folders are copied to the new places, and the paths the app keeps
/// (recent projects, setlists, the history of each project) are pointed at
/// the copies. The old folders stay exactly as they were.
library;

import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_dirs.dart';
import '../../core/fs.dart';
import '../../core/os.dart';
import '../setlist/setlist_model.dart';
import 'versions.dart';

/// The folder name of the earlier version. Kept only to find its folders.
const formerName = 'Music Maker 6';

/// The same on Linux.
const formerSlug = 'music-maker-6';

/// A folder of the earlier name and its place under the new one.
typedef FolderMove = ({String from, String to});

/// The folders to carry over on this device: the app's own three, and on
/// Windows the one where the settings file lies. That one is named after the
/// program's company and product name (windows/runner/Runner.rc) and found
/// the way the settings plugin finds it, which creates it empty.
Future<List<FolderMove>> formerFolders(AppDirs now) async {
  final former = await AppDirs.find(app: formerName, appSlug: formerSlug);
  final settings = Os.isWindows ? (await getApplicationSupportDirectory()).path : null;
  return foldersBetween(now, former, windowsSettings: settings);
}

/// [formerFolders] for given places; [windowsSettings] is the settings
/// folder of the new name, on Windows.
List<FolderMove> foldersBetween(AppDirs now, AppDirs former, {String? windowsSettings}) {
  final moves = <FolderMove>[
    (from: former.support, to: now.support),
    (from: former.cache, to: now.cache),
    (from: former.documents, to: now.documents),
    if (windowsSettings != null) (from: p.join(p.dirname(windowsSettings), formerName), to: windowsSettings),
  ];
  return [
    for (final m in moves)
      if (!p.equals(m.from, m.to)) m,
  ];
}

/// Copies every folder of [moves] that exists while its new place does not
/// (or is an empty folder). Returns the moves it made. A copy goes to a
/// `.partial` folder first and gets its name only when complete, so an
/// interrupted copy is made again at the next start. Nothing in the old
/// folders is changed or removed.
List<FolderMove> copyFormerFolders(List<FolderMove> moves) {
  final done = <FolderMove>[];
  for (final m in moves) {
    final from = fs.directory(m.from);
    if (!from.existsSync()) continue;
    switch (fs.typeSync(m.to, followLinks: false)) {
      case FileSystemEntityType.notFound:
        break;
      case FileSystemEntityType.directory when fs.directory(m.to).listSync().isEmpty:
        fs.directory(m.to).deleteSync();
      default:
        continue;
    }
    final partial = fs.directory('${m.to}.partial');
    if (partial.existsSync()) partial.deleteSync(recursive: true);
    partial.createSync(recursive: true);
    _copyInto(from, partial);
    partial.renameSync(m.to);
    done.add(m);
  }
  return done;
}

void _copyInto(Directory from, Directory to) {
  for (final e in from.listSync(followLinks: false)) {
    final target = p.join(to.path, p.basename(e.path));
    if (e is Directory) {
      _copyInto(e, fs.directory(target)..createSync());
    } else if (e is File) {
      e.copySync(target);
    }
  }
}

/// [path] in the new folder, if it lies in one of the old ones of [moves];
/// otherwise null.
String? movedPath(String path, List<FolderMove> moves) {
  for (final m in moves) {
    if (p.equals(path, m.from)) return m.to;
    if (p.isWithin(m.from, path)) return p.join(m.to, p.relative(path, from: m.from));
    // File systems of Windows and macOS do not tell letter cases apart.
    if (!Os.isLinux && p.isWithin(m.from.toLowerCase(), path.toLowerCase())) {
      return p.join(m.to, path.substring(m.from.length + 1));
    }
  }
  return null;
}

/// Points the paths the settings keep (recent projects and every other
/// setting that is a path) at the copies.
Future<void> moveSettingPaths(SharedPreferences prefs, List<FolderMove> moves) async {
  if (moves.isEmpty) return;
  for (final key in prefs.getKeys()) {
    final v = prefs.get(key);
    if (v is String) {
      final moved = movedPath(v, moves);
      if (moved != null) await prefs.setString(key, moved);
    } else if (v is List) {
      final list = v.cast<String>();
      if (list.any((s) => movedPath(s, moves) != null)) {
        await prefs.setStringList(key, [for (final s in list) movedPath(s, moves) ?? s]);
      }
    }
  }
}

/// Points the projects of the setlists in [folder] at the copies.
void moveSetlistPaths(String folder, List<FolderMove> moves) {
  final dir = fs.directory(folder);
  if (moves.isEmpty || !dir.existsSync()) return;
  for (final f in dir.listSync().whereType<File>()) {
    if (p.extension(f.path).toLowerCase() != '.$setlistExtension') continue;
    try {
      final j = jsonDecode(f.readAsStringSync());
      final items = j is Map ? j['items'] : null;
      if (items is! List) continue;
      var changed = false;
      for (final item in items) {
        final path = item is Map ? item['path'] : null;
        final moved = path is String ? movedPath(path, moves) : null;
        if (moved != null) {
          (item as Map)['path'] = moved;
          changed = true;
        }
      }
      if (changed) f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(j), flush: true);
    } on Object {
      // Not a setlist this version understands: it stays as it is.
    }
  }
}

/// The history of a project is kept under a folder named after the
/// project's path ([VersionStore.keyOf]): a project whose path moved takes
/// its history along.
void moveVersionFolders(String root, List<FolderMove> moves) {
  final dir = fs.directory(root);
  if (moves.isEmpty || !dir.existsSync()) return;
  for (final d in dir.listSync().whereType<Directory>()) {
    final path = _projectPathOf(d);
    final moved = path == null ? null : movedPath(path, moves);
    if (moved == null) continue;
    final target = fs.directory(p.join(root, VersionStore.keyOf(moved, '')));
    if (!target.existsSync() && target.path != d.path) d.renameSync(target.path);
  }
}

String? _projectPathOf(Directory d) {
  for (final f in d.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    try {
      final j = jsonDecode(f.readAsStringSync());
      if (j is Map && j['path'] is String) return j['path'] as String;
    } on Object {
      continue;
    }
  }
  return null;
}

/// Everything above, in order: before the settings are read, the folders;
/// after, [finishFormerMove] with the settings.
List<FolderMove> carryOverFolders(List<FolderMove> moves) {
  try {
    return copyFormerFolders(moves);
  } on Object {
    // A full disk or a locked file: the app starts with what it has, and the
    // old folders are still there for the next try.
    return const [];
  }
}

/// Points the settings, setlists and project histories at the copies made by
/// [carryOverFolders].
Future<void> finishFormerMove(SharedPreferences prefs, AppDirs dirs, List<FolderMove> moved) async {
  if (moved.isEmpty) return;
  try {
    await moveSettingPaths(prefs, moved);
    moveSetlistPaths(p.join(dirs.documents, 'Setlists'), moved);
    moveVersionFolders(dirs.versions, moved);
  } on Object {
    // The copies are there; only the paths still name the old folders.
  }
}
