import 'package:flutter/foundation.dart';

/// The folders that can be kept the same on several devices. [wire] is the
/// first part of every path sent to another device: do not rename them.
enum SyncFolder {
  projects('Projects'),
  exports('Exports'),
  recordings('Recordings'),

  /// Files of any kind the user puts there for the other devices.
  shared('Shared'),
  templates('Templates'),

  /// Narration takes. Projects hold copies of theirs, so this is off at first.
  narration('Narration');

  const SyncFolder(this.wire);
  final String wire;

  static const defaults = {projects, exports, recordings, shared, templates};

  /// The folder a path on the wire lies in.
  static SyncFolder? of(String path) {
    final slash = path.indexOf('/');
    if (slash <= 0) return null;
    final first = path.substring(0, slash);
    for (final f in values) {
      if (f.wire == first) return f;
    }
    return null;
  }

  static Set<SyncFolder> parse(Object? names) => {
    if (names is List)
      for (final f in values)
        if (names.contains(f.wire)) f,
  };
}

/// One file as the devices tell each other about it. [path] starts with the
/// name of its folder and has forward slashes on every system.
@immutable
class SyncFile {
  const SyncFile({required this.path, required this.size, required this.modified, required this.hash});

  final String path;
  final int size;

  /// Milliseconds since 1970, UTC.
  final int modified;

  /// SHA-256 of the content, in hex.
  final String hash;

  String get key => syncKey(path);

  SyncFile at(String path) => SyncFile(path: path, size: size, modified: modified, hash: hash);

  List<Object> toJson() => [path, size, modified, hash];

  static SyncFile? fromJson(Object? j) => switch (j) {
    [final String path, final int size, final int modified, final String hash]
        when isSafeSyncPath(path) && size >= 0 && isHash(hash) =>
      SyncFile(path: path, size: size, modified: modified, hash: hash),
    _ => null,
  };

  @override
  bool operator ==(Object other) =>
      other is SyncFile && other.path == path && other.size == size && other.modified == modified && other.hash == hash;

  @override
  int get hashCode => Object.hash(path, size, modified, hash);

  @override
  String toString() => '$path ($size, ${hash.substring(0, 6)})';
}

/// Everything a device has in its folders.
@immutable
class SyncIndex {
  const SyncIndex({required this.files, this.unsure = const {}, this.absent = const {}});

  /// By [syncKey].
  final Map<String, SyncFile> files;

  /// Keys of files that are there but could not be read, are being written,
  /// or differ from another one only in upper and lower case. They are left
  /// alone, and are not taken for deleted.
  final Set<String> unsure;

  /// Folders that do not exist (a drive that is not connected, perhaps).
  final Set<SyncFolder> absent;

  int get bytes => files.values.fold(0, (n, f) => n + f.size);

  SyncIndex only(Set<SyncFolder> folders) => SyncIndex(
    files: {
      for (final e in files.entries)
        if (folders.contains(SyncFolder.of(e.value.path))) e.key: e.value,
    },
    unsure: unsure,
    absent: absent.intersection(folders),
  );

  Map<String, Object?> toJson() => {
    'files': [for (final f in files.values) f.toJson()],
    'unsure': unsure.toList(),
    'absent': [for (final f in absent) f.wire],
  };

  static SyncIndex fromJson(Map<String, Object?> j) {
    final files = <String, SyncFile>{};
    final unsure = {...(j['unsure'] as List? ?? const []).whereType<String>()};
    for (final raw in j['files'] as List? ?? const []) {
      final f = SyncFile.fromJson(raw);
      if (f != null) {
        files[f.key] = f;
      } else if (raw case [final String path, ...]) {
        // A name this device cannot have: not the same as no file.
        unsure.add(syncKey(path));
      }
    }
    return SyncIndex(files: files, unsure: unsure, absent: SyncFolder.parse(j['absent']));
  }
}

/// Windows and phones do not tell `Song.mm6` from `song.mm6`, so nobody does.
String syncKey(String path) => path.toLowerCase();

bool isHash(String s) => _hash.hasMatch(s);
final _hash = RegExp(r'^[0-9a-f]{64}$');

final _reserved = RegExp(r'^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\.|$)', caseSensitive: false);
final _forbidden = RegExp(r'[<>:"\\|?*\x00-\x1f]');

/// Whether a path from another device names a file inside one of the
/// folders, on every system. Nothing else is ever read or written for it.
bool isSafeSyncPath(String path) {
  if (path.length > 1024 || SyncFolder.of(path) == null) return false;
  final parts = path.split('/');
  if (parts.length < 2) return false;
  for (final part in parts) {
    if (part.isEmpty || part.length > 240 || _forbidden.hasMatch(part) || _reserved.hasMatch(part)) return false;
    // This covers . and .. too: Windows drops dots and spaces at the end.
    if (part.endsWith('.') || part.endsWith(' ') || part.startsWith(' ')) return false;
  }
  return !isIgnoredName(parts.last);
}

/// Files that mean nothing on another device: what is still being written,
/// and what the system keeps for itself.
bool isIgnoredName(String name) {
  final n = name.toLowerCase();
  if (n.startsWith('.') || n.startsWith('~\$')) return true;
  if (const {'desktop.ini', 'thumbs.db'}.contains(n)) return true;
  return const ['.part', '.saving', '.mm6part', '.tmp', '.crdownload'].any(n.endsWith);
}

/// `Projects/Song.mm6` → `Projects/Song (Phone).mm6`, then `(Phone 2)`, for
/// a name that [taken] does not know yet.
String besidePath(String path, String label, bool Function(String path) taken) {
  final clean = label.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), ' ').trim();
  final short = clean.length > 40 ? clean.substring(0, 40).trim() : clean;
  final slash = path.lastIndexOf('/');
  final dot = path.lastIndexOf('.');
  final end = dot > slash + 1 ? dot : path.length;
  final name = short.isEmpty ? 'copy' : short;
  for (var n = 1; ; n++) {
    final next = '${path.substring(0, end)} ($name${n == 1 ? '' : ' $n'})${path.substring(end)}';
    if (!taken(next)) return next;
  }
}
