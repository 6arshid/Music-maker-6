import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// A WAV file of 16 or 24 bits, read for tests.
class WavAudio {
  WavAudio._(this.rate, this.channels, this.samples);

  factory WavAudio.read(String path) {
    final bytes = File(path).readAsBytesSync();
    final d = ByteData.sublistView(bytes);
    var rate = 0, channels = 0, bits = 0;
    for (var at = 12; at + 8 <= bytes.length;) {
      final name = String.fromCharCodes(bytes, at, at + 4);
      final size = d.getUint32(at + 4, Endian.little);
      final from = at + 8;
      if (name == 'fmt ') {
        channels = d.getUint16(from + 2, Endian.little);
        rate = d.getUint32(from + 4, Endian.little);
        bits = d.getUint16(from + 14, Endian.little);
      } else if (name == 'data') {
        final step = bits ~/ 8;
        final out = Float64List(size ~/ step);
        for (var i = 0, o = from; i < out.length; i++, o += step) {
          out[i] = switch (bits) {
            16 => d.getInt16(o, Endian.little) / 32768,
            24 => (d.getUint16(o, Endian.little) | (d.getInt8(o + 2) << 16)) / 8388608,
            _ => throw FormatException('$bits bits'),
          };
        }
        return WavAudio._(rate, channels, out);
      }
      at = from + size + size % 2;
    }
    throw const FormatException('no sound in the file');
  }

  final int rate;
  final int channels;

  /// −1..1, channels interleaved.
  final Float64List samples;

  double get seconds => samples.length / channels / rate;

  double get peak => samples.fold(0, (m, x) => math.max(m, x.abs()));

  /// Loudness of a stretch (RMS of all channels), in dB.
  double rmsDb([double from = 0, double? to]) {
    int at(double seconds) => math.min(samples.length, (seconds * rate).round() * channels);
    final start = at(from), end = to == null ? samples.length : at(to);
    var sum = 0.0;
    for (var i = start; i < end; i++) {
      sum += samples[i] * samples[i];
    }
    return 20 * math.log(math.max(math.sqrt(sum / math.max(1, end - start)), 1e-9)) / math.ln10;
  }
}
