import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../../core/os.dart';
import '../../services/file_dialogs.dart';
import '../../services/import/foreign_project.dart' show ClosedProgram;

/// What a browser row stands for.
enum EntryKind {
  folder,
  audio,
  project,
  midi,
  soundFont,
  builtin,

  /// An FL Studio preset or score.
  preset,
  score,

  /// A ZIP file: it may hold a project, or plugins.
  archive,

  /// A project that only its own program can read.
  closed,
}

/// A file, a folder or a built-in sound.
@immutable
class BrowserEntry {
  const BrowserEntry(this.kind, this.path, this.name);

  /// A file or folder at [path], named by its last segment. Files the
  /// app cannot use are null.
  static BrowserEntry? at(String path, {required bool folder}) {
    final name = p.basename(path);
    if (folder) {
      // Mac programs save some projects as folders.
      final project = ClosedProgram.of(name) != null;
      return BrowserEntry(project ? EntryKind.closed : EntryKind.folder, path, name.isEmpty ? path : name);
    }
    final kind = kindOfFile(name);
    return kind == null ? null : BrowserEntry(kind, path, name);
  }

  final EntryKind kind;

  /// Absolute path, or the bank id of a built-in sound (`builtin:kick`).
  final String path;

  /// What the row says: the file name, or a built-in sound's name.
  final String name;

  bool get isFolder => kind == EntryKind.folder;

  /// Something that plays as a sample (audition, channel, audio clip).
  bool get isSound => kind == EntryKind.audio || kind == EntryKind.builtin;

  /// What can be dragged onto the Channel Rack or the Playlist.
  bool get isDraggable => isSound || kind == EntryKind.soundFont;

  /// The engine's id of the sound.
  String? get sampleId => switch (kind) {
    EntryKind.audio => 'file:$path',
    EntryKind.builtin => path,
    _ => null,
  };

  @override
  bool operator ==(Object other) => other is BrowserEntry && other.kind == kind && other.path == path;

  @override
  int get hashCode => Object.hash(kind, path);

  @override
  String toString() => 'BrowserEntry(${kind.name}, $path)';
}

/// What a file is, by its extension; null = not shown.
EntryKind? kindOfFile(String name) {
  final ext = p.extension(name).toLowerCase();
  if (ext.length < 2) return null;
  final e = ext.substring(1);
  if (audioExtensions.contains(e)) return EntryKind.audio;
  if (projectExtensions.contains(e) || foreignExtensions.contains(e)) return EntryKind.project;
  if (midiExtensions.contains(e)) return EntryKind.midi;
  if (soundFontExtensions.contains(e)) return EntryKind.soundFont;
  if (presetExtensions.contains(e)) return EntryKind.preset;
  if (scoreExtensions.contains(e)) return EntryKind.score;
  if (closedExtensions.contains(e)) return EntryKind.closed;
  if (e == 'zip') return EntryKind.archive;
  return null;
}

/// Dot files and the system folders Windows keeps on every drive.
bool isHiddenName(String name) =>
    name.startsWith('.') ||
    name.startsWith(r'$') ||
    name == 'System Volume Information' ||
    name == 'desktop.ini' ||
    name == 'Thumbs.db';

/// Same file system object: case-insensitive on Windows, separators and
/// `..` normalized.
bool samePath(String a, String b) => pathKey(a) == pathKey(b);

String pathKey(String path) {
  final n = p.normalize(path);
  return Os.isWindows ? n.toLowerCase() : n;
}

/// [path] is [root] or lies below it.
bool isWithin(String root, String path) {
  final r = pathKey(root);
  final x = pathKey(path);
  return r == x || p.isWithin(r, x);
}

/// Lower case, Persian and Arabic digits as ASCII, Arabic letter forms as
/// their Persian ones, zero-width non-joiners dropped: what comparisons
/// and search look at.
String foldName(String s) {
  final out = StringBuffer();
  for (final r in s.toLowerCase().runes) {
    out.writeCharCode(switch (r) {
      >= 0x06F0 && <= 0x06F9 => 0x30 + r - 0x06F0, // ۰–۹
      >= 0x0660 && <= 0x0669 => 0x30 + r - 0x0660, // ٠–٩
      0x064A || 0x0649 => 0x06CC, // ي ى → ی
      0x0643 => 0x06A9, // ك → ک
      0x0629 => 0x0647, // ة → ه
      0x200C => 0x20, // ZWNJ
      _ => r,
    });
  }
  return out.toString();
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

/// Natural order: "Kick 2" before "kick 10", case-insensitive.
int naturalCompare(String a, String b) {
  final x = foldName(a);
  final y = foldName(b);
  var i = 0;
  var j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    if (_isDigit(cx) && _isDigit(cy)) {
      var ei = i;
      while (ei < x.length && _isDigit(x.codeUnitAt(ei))) {
        ei++;
      }
      var ej = j;
      while (ej < y.length && _isDigit(y.codeUnitAt(ej))) {
        ej++;
      }
      var si = i;
      while (si < ei - 1 && x.codeUnitAt(si) == 0x30) {
        si++;
      }
      var sj = j;
      while (sj < ej - 1 && y.codeUnitAt(sj) == 0x30) {
        sj++;
      }
      final nx = x.substring(si, ei);
      final ny = y.substring(sj, ej);
      if (nx.length != ny.length) return nx.length - ny.length;
      final c = nx.compareTo(ny);
      if (c != 0) return c;
      i = ei;
      j = ej;
      continue;
    }
    if (cx != cy) return cx - cy;
    i++;
    j++;
  }
  final rest = (x.length - i) - (y.length - j);
  return rest != 0 ? rest : a.compareTo(b);
}

/// Folders first, then files, each in natural order.
int compareEntries(BrowserEntry a, BrowserEntry b) {
  if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
  return naturalCompare(a.name, b.name);
}

BrowserEntry? _entryOf(FileSystemEntity e) {
  final name = p.basename(e.path);
  if (isHiddenName(name)) return null;
  if (e is Directory) return BrowserEntry(EntryKind.folder, e.path, name);
  if (e is File) return BrowserEntry.at(e.path, folder: false);
  // Links (junctions on Windows) are skipped: they often lead to places
  // the user cannot read, or back up the tree.
  return null;
}

/// The folders and usable files directly in [dir], folders first. Throws
/// [FileSystemException] when the folder cannot be read.
Future<List<BrowserEntry>> listFolder(String dir) async {
  final out = <BrowserEntry>[];
  await for (final e in fs.directory(dir).list(followLinks: false)) {
    final entry = _entryOf(e);
    if (entry != null) out.add(entry);
  }
  out.sort(compareEntries);
  return out;
}

/// [listFolder] without leaving the current isolate's event loop.
List<BrowserEntry> listFolderSync(String dir) {
  final out = [for (final e in fs.directory(dir).listSync(followLinks: false)) ?_entryOf(e)];
  out.sort(compareEntries);
  return out;
}

/// The words of a search, folded like names.
List<String> searchWords(String query) =>
    foldName(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList(growable: false);

/// [name] holds every one of [words] (see [searchWords]).
bool nameMatches(String name, List<String> words) {
  if (words.isEmpty) return false;
  final n = foldName(name);
  return words.every(n.contains);
}

/// A search through folders: plain data, so it can run in an isolate.
@immutable
class FolderSearch {
  const FolderSearch(this.roots, this.query, {this.limit = 400, this.maxVisited = 150000, this.maxDepth = 16});

  final List<String> roots;
  final String query;

  /// Results kept, entries looked at, and how deep below a root to go.
  final int limit;
  final int maxVisited;
  final int maxDepth;
}

/// What a search found; [complete] is false when it stopped at a limit.
@immutable
class SearchResult {
  const SearchResult(this.entries, {required this.complete});

  final List<BrowserEntry> entries;
  final bool complete;
}

/// Folders and usable files under the roots of [s] whose name holds every
/// word of the query, nearest first (breadth-first). Each folder is read
/// once, even when roots overlap; unreadable folders are skipped.
SearchResult searchFolders(FolderSearch s) {
  final words = searchWords(s.query);
  if (words.isEmpty) return const SearchResult([], complete: true);
  final out = <BrowserEntry>[];
  final seen = <String>{};
  final queue = Queue<(String, int)>()..addAll([for (final r in s.roots) (r, 0)]);
  var visited = 0;
  while (queue.isNotEmpty) {
    if (out.length >= s.limit || visited >= s.maxVisited) {
      return SearchResult(out, complete: false);
    }
    final (dir, depth) = queue.removeFirst();
    if (!seen.add(pathKey(dir))) continue;
    final List<FileSystemEntity> items;
    try {
      items = fs.directory(dir).listSync(followLinks: false);
    } on FileSystemException {
      continue;
    }
    // In display order, so subfolders are searched in the order they show
    // (the file system lists in no promised order).
    final entries = <BrowserEntry>[];
    for (final e in items) {
      visited++;
      final entry = _entryOf(e);
      if (entry != null) entries.add(entry);
    }
    entries.sort(compareEntries);
    final found = <BrowserEntry>[];
    for (final entry in entries) {
      if (entry.isFolder && depth < s.maxDepth) queue.add((entry.path, depth + 1));
      if (nameMatches(entry.name, words)) found.add(entry);
    }
    final room = s.limit - out.length;
    out.addAll(found.length > room ? found.sublist(0, room) : found);
    if (found.length > room) return SearchResult(out, complete: false);
  }
  return SearchResult(out, complete: true);
}

// ---- the tree -------------------------------------------------------------

/// The top-level groups of the browser ([search] holds search results and
/// never shows as a row).
enum RootKind { builtin, favorites, recordings, projects, folder, search }

@immutable
class BrowserRoot {
  const BrowserRoot(this.kind, [this.path]);

  final RootKind kind;

  /// The folder it lists (recordings, projects, user folders).
  final String? path;

  String get id => kind == RootKind.folder ? 'root:${pathKey(path!)}' : 'root:${kind.name}';

  @override
  bool operator ==(Object other) => other is BrowserRoot && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Node id of [entry] under [root]: the same folder can show in two roots
/// (a favorite inside a user folder) and opens separately in each.
String nodeId(BrowserRoot root, BrowserEntry entry) =>
    '${root.id}|${entry.kind == EntryKind.builtin ? entry.path : pathKey(entry.path)}';

/// A folder's content as the browser has it.
@immutable
class FolderListing {
  const FolderListing({this.folder, this.entries = const [], this.loading = false, this.error});

  /// The folder, spelled as it was opened.
  final String? folder;
  final List<BrowserEntry> entries;

  /// Being read (the previous entries, if any, stay shown meanwhile).
  final bool loading;

  /// Why it could not be read.
  final String? error;
}

enum RowKind { root, entry, loading, empty, error }

/// One line of the flattened tree.
@immutable
class BrowserRow {
  const BrowserRow({
    required this.id,
    required this.kind,
    required this.depth,
    required this.root,
    this.entry,
    this.expanded = false,
    this.message,
  });

  final String id;
  final RowKind kind;
  final int depth;

  /// The root this row is, or lies under.
  final BrowserRoot root;
  final BrowserEntry? entry;
  final bool expanded;

  /// Error text of an [RowKind.error] row.
  final String? message;

  bool get expandable => kind == RowKind.root || (entry?.isFolder ?? false);
}

/// The visible rows of the tree: every root, and below each open node its
/// children. [childrenOf] gives what a root holds directly (null = its
/// folder's listing); folder listings come from [listings] by path key.
List<BrowserRow> flattenTree({
  required List<BrowserRoot> roots,
  required Set<String> expanded,
  required Map<String, FolderListing> listings,
  required List<BrowserEntry>? Function(BrowserRoot root) childrenOf,
}) {
  final rows = <BrowserRow>[];
  void addListing(BrowserRoot root, FolderListing? listing, int depth, String parent) {
    if (listing == null || (listing.loading && listing.entries.isEmpty)) {
      rows.add(BrowserRow(id: '$parent#loading', kind: RowKind.loading, depth: depth, root: root));
      return;
    }
    if (listing.error != null) {
      rows.add(BrowserRow(id: '$parent#error', kind: RowKind.error, depth: depth, root: root, message: listing.error));
      return;
    }
    if (listing.entries.isEmpty) {
      rows.add(BrowserRow(id: '$parent#empty', kind: RowKind.empty, depth: depth, root: root));
      return;
    }
    for (final e in listing.entries) {
      final id = nodeId(root, e);
      final open = e.isFolder && expanded.contains(id);
      rows.add(BrowserRow(id: id, kind: RowKind.entry, depth: depth, root: root, entry: e, expanded: open));
      if (open) addListing(root, listings[pathKey(e.path)], depth + 1, id);
    }
  }

  for (final root in roots) {
    final open = expanded.contains(root.id);
    rows.add(BrowserRow(id: root.id, kind: RowKind.root, depth: 0, root: root, expanded: open));
    if (!open) continue;
    final direct = childrenOf(root);
    addListing(root, direct == null ? listings[pathKey(root.path!)] : FolderListing(entries: direct), 1, root.id);
  }
  return rows;
}
