import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../file_dialogs.dart' show audioExtensions, safeFileName, soundFontExtensions;
import '../zip_streams.dart';

/// ZIP files that hold a project of another program and its sounds: what
/// many of them write to pass a song on, or a folder packed by hand.

/// Copies that programs keep by themselves, and what a Mac adds.
final _aside = RegExp(r'(^|/)(backups?|autosave|__macosx|\.[^/]*)(/|$)', caseSensitive: false);

String _nameOf(ArchiveFile f) => f.name.replaceAll(r'\', '/');

/// The project among [files]: the one that lies highest, and the last one
/// saved when there are several. [isProject] tells by the name.
ArchiveFile? _project(Iterable<ArchiveFile> files, bool Function(String name) isProject) {
  int depth(ArchiveFile f) => '/'.allMatches(_nameOf(f)).length;
  ArchiveFile? best;
  for (final f in files) {
    final name = _nameOf(f);
    if (!f.isFile || f.isSymbolicLink || _aside.hasMatch(name) || !isProject(name)) continue;
    if (best == null ||
        depth(f) < depth(best) ||
        depth(f) == depth(best) && (f.lastModDosTime ?? 0) > (best.lastModDosTime ?? 0)) {
      best = f;
    }
  }
  return best;
}

T? _read<T>(String zip, T? Function(Archive archive) use) {
  final input = zipInput(zip);
  try {
    return use(ZipDecoder().decodeStream(input));
  } finally {
    input.closeSync();
  }
}

/// The name of the project in [zip]; null when there is none, or when it is
/// no ZIP file. Only its list of files is read.
String? projectInZip(String zip, bool Function(String name) isProject) {
  try {
    return _read(zip, (archive) {
      final found = _project(archive, isProject);
      return found == null ? null : _nameOf(found);
    });
  } on Object {
    // The decoder throws errors of many kinds.
    return null;
  }
}

/// Unpacks the project in [zip] and its sounds into a folder of their own in
/// [mediaDir], the way they lie in the file, and returns the path of the
/// project; null when there is none. What is there already stays. Entries
/// that point outside are left out.
String? unpackProject(String zip, String mediaDir, bool Function(String name) isProject) => _read(zip, (archive) {
  final project = _project(archive, isProject);
  if (project == null) return null;
  final wanted = [
    project,
    for (final f in archive)
      if (f.isFile && !f.isSymbolicLink && !_aside.hasMatch(_nameOf(f)) && _isSound(f.name)) f,
  ];
  // The same contents go to the same folder, others never do.
  var mark = 7;
  for (final f in wanted) {
    for (final c in '${_nameOf(f)}|${f.crc32}|${f.size}'.codeUnits) {
      mark = (mark * 31 + c) & 0xFFFFFFFFFFFF;
    }
  }
  final title = safeFileName(p.basenameWithoutExtension(zip));
  final folder = p.join(
    mediaDir,
    '${title.length > 40 ? title.substring(0, 40).trim() : title}-${mark.toRadixString(16)}',
  );

  String? place(ArchiveFile f) {
    final parts = _nameOf(f).split('/').where((x) => x.isNotEmpty && x != '.').toList();
    if (parts.isEmpty || parts.contains('..') || parts.first.contains(':')) return null;
    final to = p.normalize(p.joinAll([folder, ...parts.map(safeFileName)]));
    if (!p.isWithin(folder, to)) return null;
    final there = fs.file(to);
    if (there.existsSync() && there.lengthSync() == f.size) return to;
    fs.directory(p.dirname(to)).createSync(recursive: true);
    final out = zipOutput('$to.part');
    try {
      f.writeContent(out);
    } finally {
      out.closeSync();
    }
    fs.file('$to.part').renameSync(to);
    return to;
  }

  wanted.skip(1).forEach(place);
  return place(project);
});

bool _isSound(String name) {
  final ext = p.extension(name).toLowerCase();
  return ext.length > 1 &&
      (audioExtensions.contains(ext.substring(1)) || soundFontExtensions.contains(ext.substring(1)));
}
