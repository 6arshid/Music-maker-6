import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import 'draft.dart';
import 'equivalents.dart';

/// Finds the sound files of an imported song: where the file says, or next
/// to the project when the song came from another computer.
class SampleFinder {
  SampleFinder(this.song, this.projectFolder, {this.libraries = const []});

  final DraftSong song;
  final String projectFolder;

  /// Folders of sounds that came with the other program or that the user
  /// keeps for it.
  final List<String> libraries;
  final _known = <String, String>{};

  /// The engine's sample id for [path]. [factory]: it came with the other
  /// program, so when it is not here one of our sounds may play instead.
  /// What is not found keeps its path, and is asked for later.
  String idOf(String path, {List<String> also = const [], bool factory = false}) =>
      _known[path] ??= _idOf([path, ...also], factory: factory);

  String _idOf(List<String> paths, {required bool factory}) {
    for (final path in paths) {
      if (_find(path) case final found?) return 'file:$found';
    }
    final name = nameOf(paths.first);
    if (factory) {
      if (nearestSound(paths.first) case final sound?) {
        song.note(RemarkKind.sound, name, sound.substring(8));
        return sound;
      }
    }
    final path = paths.firstWhere(p.isAbsolute, orElse: () => p.join(projectFolder, paths.first));
    return 'file:${p.normalize(path)}';
  }

  static String nameOf(String path) => path.split(RegExp(r'[\\/]')).last;

  String? _find(String path) {
    if (path.isEmpty) return null;
    final parts = path.split(RegExp(r'[\\/]')).where((x) => x.isNotEmpty && x != '.').toList();
    if (parts.isEmpty) return null;
    String? there(String candidate) {
      try {
        return fs.file(candidate).existsSync() ? p.normalize(candidate) : null;
      } on FileSystemException {
        return null;
      }
    }

    if (p.isAbsolute(path)) {
      if (there(path) case final x?) return x;
    } else {
      for (final root in [projectFolder, ...libraries]) {
        if (there(p.joinAll([root, ...parts])) case final x?) return x;
      }
    }
    // Ever less of its folders, so that the song may have been moved.
    final own = parts.where((x) => x != '..').toList();
    for (var skip = own.length > 5 ? own.length - 5 : 0; skip < own.length; skip++) {
      for (final root in [projectFolder, if (skip < own.length - 1) ...libraries]) {
        if (there(p.joinAll([root, ...own.skip(skip)])) case final x?) return x;
      }
    }
    return null;
  }
}

/// How long the sound `file:…` is, in seconds; null when that is not known
/// without decoding it (only WAV files say so at their start).
double? secondsOf(String sampleId) {
  if (!sampleId.startsWith('file:')) return null;
  final RandomAccessFile f;
  try {
    f = fs.file(sampleId.substring(5)).openSync();
  } on FileSystemException {
    return null;
  }
  try {
    final size = f.lengthSync();
    final head = f.readSync(12);
    if (head.length < 12 || String.fromCharCodes(head, 0, 4) != 'RIFF' || String.fromCharCodes(head, 8, 12) != 'WAVE') {
      return null;
    }
    var rate = 0;
    for (var at = 12; at + 8 <= size;) {
      f.setPositionSync(at);
      final chunk = ByteData.sublistView(f.readSync(24));
      if (chunk.lengthInBytes < 8) return null;
      final name = String.fromCharCodes(Uint8List.sublistView(chunk, 0, 4));
      final length = chunk.getUint32(4, Endian.little);
      if (name == 'fmt ' && chunk.lengthInBytes >= 20) rate = chunk.getUint32(16, Endian.little);
      if (name == 'data') return rate == 0 ? null : (length < size - at - 8 ? length : size - at - 8) / rate;
      at += 8 + length + (length & 1);
    }
    return null;
  } on FileSystemException {
    return null;
  } finally {
    f.closeSync();
  }
}
