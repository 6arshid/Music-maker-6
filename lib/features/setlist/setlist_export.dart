import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/fs.dart';
import '../../services/narration/wav.dart';

/// Joins WAV files of the same format into one, with [pauses] seconds of
/// silence after each (by index; missing = none). Streams: no file is held
/// in memory whole. Throws [FormatException] when the files differ.
void joinWavs(List<String> files, String target, {List<double> pauses = const []}) {
  if (files.isEmpty) throw const FormatException('nothing to join');
  WavInfo? format;
  final out = fs.file('$target.part')..parent.createSync(recursive: true);
  final raf = out.openSync(mode: FileMode.write);
  var data = 0;
  try {
    raf.writeFromSync(Uint8List(44));
    for (var i = 0; i < files.length; i++) {
      final f = fs.file(files[i]).openSync();
      try {
        final head = f.readSync(math.min(f.lengthSync(), 1 << 16));
        final info = parseWav(Uint8List.fromList(head));
        if (info == null) throw FormatException('not a WAV file', p.basename(files[i]));
        if (format == null) {
          format = info;
        } else if (info.sampleRate != format.sampleRate ||
            info.channels != format.channels ||
            info.bitsPerSample != format.bitsPerSample ||
            info.format != format.format) {
          throw FormatException('a different format', p.basename(files[i]));
        }
        f.setPositionSync(info.dataStart);
        // The header alone was read: the data size comes from its chunk.
        final declared = ByteData.sublistView(Uint8List.fromList(head)).getUint32(info.dataStart - 4, Endian.little);
        final rest = f.lengthSync() - info.dataStart;
        var left = declared == 0 || declared == 0xFFFFFFFF || declared > rest ? rest : declared;
        while (left > 0) {
          final chunk = f.readSync(left < (1 << 20) ? left : (1 << 20));
          if (chunk.isEmpty) break;
          raf.writeFromSync(chunk);
          left -= chunk.length;
          data += chunk.length;
        }
      } finally {
        f.closeSync();
      }
      final pause = i < pauses.length ? pauses[i] : 0.0;
      if (pause > 0 && i < files.length - 1) {
        final fmt = format;
        final bytes = (pause * fmt.sampleRate).round() * fmt.frameBytes;
        raf.writeFromSync(Uint8List(bytes));
        data += bytes;
      }
    }
    final fmt = format!;
    final h = ByteData(44);
    final u = h.buffer.asUint8List();
    void tag(int at, String text) => u.setAll(at, text.codeUnits);
    tag(0, 'RIFF');
    h.setUint32(4, 36 + data, Endian.little);
    tag(8, 'WAVEfmt ');
    h
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, fmt.format == 0xFFFE ? (fmt.bitsPerSample == 32 ? 3 : 1) : fmt.format, Endian.little)
      ..setUint16(22, fmt.channels, Endian.little)
      ..setUint32(24, fmt.sampleRate, Endian.little)
      ..setUint32(28, fmt.sampleRate * fmt.frameBytes, Endian.little)
      ..setUint16(32, fmt.frameBytes, Endian.little)
      ..setUint16(34, fmt.bitsPerSample, Endian.little);
    tag(36, 'data');
    h.setUint32(40, data, Endian.little);
    raf
      ..setPositionSync(0)
      ..writeFromSync(u);
  } finally {
    raf.closeSync();
  }
  final dest = fs.file(target);
  if (dest.existsSync()) dest.deleteSync();
  out.renameSync(target);
}
