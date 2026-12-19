import 'dart:io' show PathNotFoundException;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/background.dart';
import '../../core/fs.dart';
import '../../core/os.dart';
import '../midi_file.dart';
import 'ableton.dart';
import 'bundle.dart';
import 'dawproject.dart';
import 'draft.dart';
import 'fl_mobile.dart';
import 'fl_studio.dart';
import 'lmms.dart';
import 'reaper.dart';
import 'samples.dart';

/// The programs whose projects can be opened.
enum ForeignProgram {
  flStudio('FL Studio'),
  flStudioMobile('FL Studio Mobile'),
  reaper('REAPER'),
  ableton('Ableton Live'),
  lmms('LMMS'),

  /// Not one program but what several write for each other: Cubase 14,
  /// Studio One, Bitwig Studio and more.
  dawProject('DAWproject');

  const ForeignProgram(this.title);

  final String title;

  /// Which program [path] is from, by its extension; null = none of them.
  static ForeignProgram? of(String path) => switch (p.extension(path).toLowerCase()) {
    '.flp' => flStudio,
    '.flm' => flStudioMobile,
    '.rpp' => reaper,
    '.als' => ableton,
    '.mmp' || '.mmpz' => lmms,
    '.dawproject' => dawProject,
    _ => null,
  };

  /// The same for a ZIP file: which program the project in it is from. Its
  /// list of files has to be read for that.
  static ForeignProgram? inside(String path) {
    if (p.extension(path).toLowerCase() != '.zip') return of(path);
    final project = projectInZip(path, (name) => of(name) != null);
    return project == null ? null : of(project);
  }
}

/// Programs that keep their projects to themselves: nobody outside knows
/// how they are written, but they have ways to pass a song on.
enum ClosedProgram {
  cubase('Cubase'),
  garageBand('GarageBand'),
  logic('Logic Pro'),
  proTools('Pro Tools'),
  studioOne('Studio One');

  const ClosedProgram(this.title);

  final String title;

  static ClosedProgram? of(String path) => switch (p.extension(path).toLowerCase()) {
    '.cpr' => cubase,
    '.band' => garageBand,
    '.logicx' || '.logic' => logic,
    '.ptx' || '.ptf' => proTools,
    '.song' => studioOne,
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
///
/// Sounds that come inside the file are unpacked into [mediaDir].
Future<ForeignProject> readForeignProject(String path, {required String mediaDir}) =>
    inBackground(() => readForeignProjectSync(path, mediaDir: mediaDir));

ForeignProject readForeignProjectSync(String path, {required String mediaDir, List<String>? libraries}) {
  return _guarded(() {
    var file = path;
    if (p.extension(path).toLowerCase() == '.zip') {
      final unpacked = unpackProject(path, mediaDir, (name) => ForeignProgram.of(name) != null);
      if (unpacked == null) throw const FormatException('there is no project in it');
      file = unpacked;
    }
    final program = ForeignProgram.of(file);
    if (program == null) throw const FormatException('unknown extension');
    final from = libraries ?? soundFolders(program);
    DraftSong read(DraftSong Function(Uint8List bytes, {required String folder, List<String> libraries}) reader) =>
        reader(fs.file(file).readAsBytesSync(), folder: p.dirname(p.absolute(file)), libraries: from);
    final song = switch (program) {
      ForeignProgram.flStudio => read(readFlStudio),
      ForeignProgram.flStudioMobile => read(readFlMobile),
      ForeignProgram.reaper => read(readReaper),
      ForeignProgram.ableton => read(readAbleton),
      ForeignProgram.lmms => read(readLmms),
      ForeignProgram.dawProject => readDawProject(file, mediaDir: mediaDir, libraries: from),
    };
    return (program: program, song: song, seconds: {for (final id in song.unmeasured) id: ?secondsOf(id)});
  });
}

/// Reads an FL Studio preset (`.fst`): its instruments are channels of the
/// song, its effects are on the master. Throws [ForeignProjectException].
Future<DraftSong> readForeignPreset(String path) => inBackground(() => readForeignPresetSync(path));

DraftSong readForeignPresetSync(String path, {List<String>? libraries}) => _guarded(
  () => readFlPreset(
    fs.file(path).readAsBytesSync(),
    folder: p.dirname(p.absolute(path)),
    libraries: libraries ?? soundFolders(ForeignProgram.flStudio),
    name: p.basenameWithoutExtension(path),
  ),
);

/// Reads an FL Studio score (`.fsc`). Throws [ForeignProjectException].
Future<MidiSong> readForeignScore(String path) => inBackground(() => readForeignScoreSync(path));

MidiSong readForeignScoreSync(String path) =>
    _guarded(() => readFlScore(fs.file(path).readAsBytesSync(), name: p.basenameWithoutExtension(path)));

T _guarded<T>(T Function() read) {
  try {
    return read();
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
  final env = environment ?? Os.environment;
  String? at(String key) => (env[key]?.isNotEmpty ?? false) ? env[key] : null;
  final home = at('USERPROFILE') ?? at('HOME');
  final documents = home == null ? null : p.join(home, 'Documents');
  final programs = {?at('ProgramFiles'), ?at('ProgramFiles(x86)')};

  /// The folders in [parent] whose names start with [start], newest first.
  List<String> like(String parent, String start) {
    try {
      return [
        for (final e in fs.directory(parent).listSync())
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
    ForeignProgram.flStudioMobile => [
      if (documents != null) ...[
        p.join(documents, 'Image-Line', 'Downloads', 'FL Studio Mobile Factory Data'),
        p.join(documents, 'Image-Line', 'FL Studio Mobile'),
        p.join(documents, 'Image-Line', 'FL Studio Mobile 3'),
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
    ForeignProgram.reaper || ForeignProgram.dawProject => const <String>[],
  };
  return [
    for (final x in folders)
      if (fs.directory(x).existsSync()) x,
  ];
}
