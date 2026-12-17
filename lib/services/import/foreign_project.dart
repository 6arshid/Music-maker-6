import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'ableton.dart';
import 'draft.dart';
import 'fl_studio.dart';
import 'lmms.dart';
import 'reaper.dart';
import 'samples.dart';

/// The programs whose projects can be opened.
enum ForeignProgram {
  flStudio('FL Studio'),
  reaper('REAPER'),
  ableton('Ableton Live'),
  lmms('LMMS');

  const ForeignProgram(this.title);

  final String title;

  /// Which program [path] is from, by its extension; null = none of them.
  static ForeignProgram? of(String path) => switch (p.extension(path).toLowerCase()) {
    '.flp' => flStudio,
    '.rpp' => reaper,
    '.als' => ableton,
    '.mmp' || '.mmpz' => lmms,
    _ => null,
  };
}

enum ForeignProjectError {
  notFound,

  /// Damaged, or not what its extension says.
  unreadable,

  /// Written by a trial version, which locks its projects.
  locked,
}

class ForeignProjectException implements Exception {
  const ForeignProjectException(this.error, [this.detail = '']);

  final ForeignProjectError error;

  /// For the error log.
  final String detail;

  @override
  String toString() => 'ForeignProjectException(${error.name}): $detail';
}

/// [seconds]: the lengths of those [DraftSong.unmeasured] sounds that say
/// so themselves.
typedef ForeignProject = ({ForeignProgram program, DraftSong song, Map<String, double> seconds});

/// Reads a project of another program in a worker isolate. The file is only
/// read. Throws [ForeignProjectException].
Future<ForeignProject> readForeignProject(String path) => Isolate.run(() => readForeignProjectSync(path));

ForeignProject readForeignProjectSync(String path, {List<String>? libraries}) {
  final program = ForeignProgram.of(path);
  if (program == null) throw const ForeignProjectException(ForeignProjectError.unreadable, 'unknown extension');
  final read = switch (program) {
    ForeignProgram.flStudio => readFlStudio,
    ForeignProgram.reaper => readReaper,
    ForeignProgram.ableton => readAbleton,
    ForeignProgram.lmms => readLmms,
  };
  try {
    final song = read(
      File(path).readAsBytesSync(),
      folder: p.dirname(p.absolute(path)),
      libraries: libraries ?? soundFolders(program),
    );
    return (program: program, song: song, seconds: {for (final id in song.unmeasured) id: ?secondsOf(id)});
  } on LockedProject {
    throw const ForeignProjectException(ForeignProjectError.locked);
  } on PathNotFoundException catch (e) {
    throw ForeignProjectException(ForeignProjectError.notFound, '$e');
  } on Object catch (e, s) {
    // Errors too: a damaged file leads the readers anywhere.
    throw ForeignProjectException(ForeignProjectError.unreadable, '$e\n$s');
  }
}

/// Where [program] and its users keep sounds on this computer.
List<String> soundFolders(ForeignProgram program, [Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  String? at(String key) => (env[key]?.isNotEmpty ?? false) ? env[key] : null;
  final home = at('USERPROFILE') ?? at('HOME');
  final documents = home == null ? null : p.join(home, 'Documents');
  final programs = {?at('ProgramFiles'), ?at('ProgramFiles(x86)')};

  /// The folders in [parent] whose names start with [start], newest first.
  List<String> like(String parent, String start) {
    try {
      return [
        for (final e in Directory(parent).listSync())
          if (e is Directory && p.basename(e.path).toLowerCase().startsWith(start)) e.path,
      ]..sort((a, b) => b.compareTo(a));
    } on FileSystemException {
      return const [];
    }
  }

  final folders = switch (program) {
    ForeignProgram.flStudio => [
      for (final x in programs) ...like(p.join(x, 'Image-Line'), 'fl studio'),
      if (documents != null) ...[
        p.join(documents, 'Image-Line', 'FL Studio'),
        p.join(documents, 'Image-Line'),
        p.join(documents, 'Image-Line', 'Downloads'),
      ],
    ],
    ForeignProgram.ableton => [
      if (documents != null) p.join(documents, 'Ableton', 'User Library'),
      if (at('ProgramData') case final data?)
        for (final x in like(p.join(data, 'Ableton'), 'live')) p.join(x, 'Resources', 'Core Library'),
    ],
    ForeignProgram.lmms => [
      if (documents != null) ...[
        p.join(documents, 'lmms', 'samples'),
        p.join(documents, 'lmms', 'samples', 'soundfonts'),
      ],
      for (final x in programs) p.join(x, 'LMMS', 'data', 'samples'),
    ],
    ForeignProgram.reaper => const <String>[],
  };
  return [
    for (final x in folders)
      if (Directory(x).existsSync()) x,
  ];
}
